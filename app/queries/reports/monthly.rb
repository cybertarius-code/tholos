# Informe mensual (US-0305), sin tablas de informes: SQL agregado sobre los
# movimientos (PRD-F3 §5).
#
# - Real = conciliados o pendientes (Transaction.actual), sin transferencias ni
#   ajustes (Transaction.income_and_expense).
# - Ingreso o gasto lo da categories.kind, sumando con signo: una devolución
#   resta del gasto y un ingreso negativo, de los ingresos. Sin categoría, cuenta
#   por su signo (ADR-0014 H).
# - Solo la moneda base del hogar; lo de otras monedas queda fuera con su total
#   en un aviso (sin conversión hasta F6).
# - Los gastos van en positivo: 120 € gastados son 12_000.
module Reports
  class Monthly
    SAVINGS_KINDS = %w[ savings investment ].freeze
    DEBT_KINDS = Account::LIABILITY_KINDS

    # Una fila del desglose por categoría. category nil = "Sin categoría";
    # general: lo apuntado directamente en un padre con hijas ("{Padre} (general)")
    Row = Data.define(:category, :general, :cents, :children) do
      def uncategorized? = category.nil?
    end

    # Los padres de gasto agrupados por su grupo de informe
    Group = Data.define(:report_group, :rows) do
      def cents = rows.sum(&:cents)
    end

    # Diferencia con el mes anterior; percent nil si el anterior era 0
    Variation = Data.define(:cents, :percent)

    attr_reader :household, :month, :currency

    # categories: las del hogar ya cargadas (las comparte con el mes anterior)
    def initialize(household, month, categories: nil)
      @household = household
      @month = month.to_date.beginning_of_month
      @currency = household.base_currency
      @categories = categories
    end

    def range
      month.all_month
    end

    def previous
      @previous ||= self.class.new(household, month.prev_month, categories: categories)
    end

    def income_cents
      flow_total("income")
    end

    def expense_cents
      flow_total("expense")
    end

    def balance_cents
      income_cents - expense_cents
    end

    # % del balance sobre los ingresos; sin valor si no hay ingresos
    def savings_rate
      return unless income_cents.positive?

      Rational(balance_cents * 100, income_cents)
    end

    # Transferencias netas del mes hacia cuentas de ahorro e inversión
    def savings_cents
      transfer_total(SAVINGS_KINDS)
    end

    # Transferencias netas hacia tarjetas y préstamos
    def debt_payment_cents
      transfer_total(DEBT_KINDS)
    end

    # Ajustes de saldo del mes: fuera de ingresos y gastos (ADR-0014 F)
    def adjustments_cents
      transfer_sums.sum { |(adjustment, _kind), cents| adjustment ? cents : 0 }
    end

    # Sin nada que contar en la moneda base (tampoco ajustes ni transferencias)
    def empty?
      base_entries.empty? && transfer_sums.empty?
    end

    # Variación de una cifra respecto al mes anterior: variation(:income_cents)
    def variation(figure)
      current = public_send(figure)
      before = previous.public_send(figure)
      return if current.nil? || before.nil?

      delta = current - before
      Variation.new(delta, before.zero? ? nil : Rational(delta * 100, before.abs))
    end

    # Padres de gasto con sus hijas, por grupo de informe y de más a menos
    def expense_groups
      @expense_groups ||= category_rows("expense")
        .group_by { |row| row.category.report_group || "other" }
        .map { |group, rows| Group.new(group, rows) }
        .sort_by { |group| [ -group.cents, Category::REPORT_GROUPS.index(group.report_group) ] }
    end

    # Todo el gasto por padre (y "Sin categoría"), de más a menos: el donut
    def expense_rows
      @expense_rows ||= [ *category_rows("expense"), uncategorized_row("expense") ].compact.sort_by { |row| -row.cents }
    end

    def uncategorized_expense
      uncategorized_row("expense")
    end

    # Ingresos por padre, con "Sin categoría" al final
    def income_rows
      @income_rows ||= [ *category_rows("income"), uncategorized_row("income") ].compact
    end

    # Fuera del informe por estar en otra moneda: { "USD" => { income: 250000, expense: 1200 } }
    def other_currencies
      @other_currencies ||= entries.reject { |entry| entry.currency == currency }.group_by(&:currency).sort.to_h do |code, list|
        [ code, { income: list.select { |e| e.flow == "income" }.sum(&:cents), expense: list.select { |e| e.flow == "expense" }.sum(&:cents) } ]
      end.reject { |_, totals| totals.values.all?(&:zero?) }
    end

    private
      # Una suma de movimientos: categoría, moneda, flujo y céntimos con el signo
      # del flujo (un gasto de 12 € son 1200; una devolución, negativa)
      Entry = Data.define(:category_id, :currency, :flow, :cents)

      # Una consulta: suma por categoría y moneda, y por signo si no hay categoría
      def entries
        @entries ||= Transaction.actual.income_and_expense.where(household_id: household.id, date: range)
          .group(:category_id, :currency, Arel.sql("CASE WHEN transactions.category_id IS NULL THEN transactions.amount_cents > 0 END"))
          .sum(:amount_cents)
          .filter_map do |(category_id, code, positive), cents|
            flow = category_id ? categories_by_id[category_id]&.kind : (positive ? "income" : "expense")
            next unless flow

            Entry.new(category_id, code, flow, flow == "income" ? cents : -cents)
          end
      end

      def base_entries
        @base_entries ||= entries.select { |entry| entry.currency == currency }
      end

      def flow_total(flow)
        base_entries.select { |entry| entry.flow == flow }.sum(&:cents)
      end

      # Céntimos por categoría (nil = sin categoría) de un flujo
      def cents_by_category(flow)
        (@cents_by_category ||= {})[flow] ||= base_entries.select { |entry| entry.flow == flow }
          .group_by(&:category_id).transform_values { |list| list.sum(&:cents) }
      end

      # Hijas sumadas en su padre; lo apuntado en el padre, en su fila "(general)"
      def category_rows(flow)
        sums = cents_by_category(flow)
        roots = categories.select { |category| category.root? && category.kind == flow }
        roots.filter_map do |root|
          kids = children_of(root)
          own = sums.fetch(root.id, 0)
          next(own.zero? ? nil : Row.new(root, false, own, [])) if kids.empty?

          children = kids.filter_map { |child| sums[child.id].to_i.nonzero? && Row.new(child, false, sums[child.id], []) }
          children << Row.new(root, true, own, []) unless own.zero?
          Row.new(root, false, children.sum(&:cents), children.sort_by { |row| -row.cents }) if children.any?
        end.sort_by { |row| -row.cents }
      end

      def uncategorized_row(flow)
        cents = cents_by_category(flow).fetch(nil, 0)
        Row.new(nil, false, cents, []) unless cents.zero?
      end

      # Una consulta: transferencias (por tipo de la cuenta) y ajustes del mes
      def transfer_sums
        @transfer_sums ||= Transaction.actual.where(household_id: household.id, date: range, currency: currency)
          .where("transactions.transfer_id IS NOT NULL OR transactions.adjustment")
          .joins(:account).group(:adjustment, "accounts.kind").sum(:amount_cents)
      end

      def transfer_total(kinds)
        transfer_sums.sum { |(adjustment, kind), cents| !adjustment && kinds.include?(kind) ? cents : 0 }
      end

      # Todas las del hogar, también las archivadas: pueden tener movimientos
      def categories
        @categories ||= Category.where(household_id: household.id).ordered.to_a
      end

      def categories_by_id
        @categories_by_id ||= categories.index_by(&:id)
      end

      def children_of(root)
        (@children ||= categories.reject(&:root?).group_by(&:parent_id)).fetch(root.id, [])
      end
  end
end
