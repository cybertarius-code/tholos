# Lo común a los informes mensual (US-0305) y anual (US-0306) sobre un rango de
# fechas, sin tablas de informes: SQL agregado sobre los movimientos (PRD-F3 §5).
#
# - Real = conciliados o pendientes (Transaction.actual), sin transferencias ni
#   ajustes (Transaction.income_and_expense).
# - Ingreso o gasto lo da categories.kind, sumando con signo: una devolución
#   resta del gasto y un ingreso negativo, de los ingresos. Sin categoría, cuenta
#   por su signo (ADR-0014 H).
# - En la moneda base del hogar: cada movimiento en otra moneda se convierte con
#   el tipo de su día (ExchangeRate, US-0612). El informe dice cuánto incluye
#   convertido, y lo que no tiene tipo queda fuera con su total en un aviso.
# - Los gastos van en positivo: 120 € gastados son 12_000.
module Reports
  class Period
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

    attr_reader :household, :range, :currency

    # categories: las del hogar ya cargadas (para compartirlas entre informes)
    def initialize(household, range, categories: nil)
      @household = household
      @range = range
      @currency = household.base_currency
      @categories = categories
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

    # Sin nada que contar, tampoco convertido (tampoco ajustes ni transferencias)
    def empty?
      base_entries.empty? && transfer_sums.empty?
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

    # Gasto por categoría (sin "Sin categoría"): { category_id => céntimos }
    def expense_by_category
      cents_by_category("expense").except(nil)
    end

    # Fuera del informe por no tener tipo de cambio, en su moneda: { "USD" => { income: 250000, expense: 1200 } }
    def other_currencies
      @other_currencies ||= totals_in_their_currency(&:missing_cents)
    end

    # Incluido y convertido, en su moneda: { "USD" => { income: 250000, expense: 1200 } }
    def converted_currencies
      @converted_currencies ||= totals_in_their_currency(&:original_cents)
    end

    private
      # Una suma de movimientos: mes, categoría, moneda, flujo y céntimos con el
      # signo del flujo (un gasto de 12 € son 1200; una devolución, negativa).
      # cents: en moneda base, nil si nada tiene tipo; original_cents: eso mismo
      # en su moneda; missing_cents: lo que no tiene tipo, en su moneda
      Entry = Data.define(:month, :category_id, :currency, :flow, :cents, :original_cents, :missing_cents)

      ENTRY_KEYS = [ Arel.sql("date_trunc('month', transactions.date)::date"), Arel.sql("transactions.category_id"), Arel.sql("transactions.currency"),
                     Arel.sql("CASE WHEN transactions.category_id IS NULL THEN transactions.amount_cents > 0 END") ].freeze

      # Una consulta: suma por mes, categoría y moneda, y por signo si no hay categoría
      def entries
        @entries ||= Transaction.actual.income_and_expense.with_exchange_rate.where(household_id: household.id, date: range)
          .group(*ENTRY_KEYS).pluck(*ENTRY_KEYS, *ExchangeRate.totals_sql(currency))
          .filter_map do |month, category_id, code, positive, *sums|
            flow = category_id ? categories_by_id[category_id]&.kind : (positive ? "income" : "expense")
            next unless flow

            Entry.new(month, category_id, code, flow, *sums.map { |cents| flow == "income" || cents.nil? ? cents : -cents })
          end
      end

      def totals_in_their_currency(&amount)
        entries.reject { |entry| entry.currency == currency }.group_by(&:currency).sort.to_h do |code, list|
          [ code, %w[ income expense ].to_h { |flow| [ flow.to_sym, list.select { |entry| entry.flow == flow }.sum(&amount) ] } ]
        end.reject { |_, totals| totals.values.all?(&:zero?) }
      end

      def base_entries
        @base_entries ||= entries.reject { |entry| entry.cents.nil? }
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
        @transfer_sums ||= Transaction.actual.with_exchange_rate.where(household_id: household.id, date: range)
          .where("transactions.transfer_id IS NOT NULL OR transactions.adjustment")
          .joins(:account).group(:adjustment, "accounts.kind")
          .pluck(:adjustment, "accounts.kind", ExchangeRate.totals_sql(currency).first)
          .filter_map { |adjustment, kind, cents| [ [ adjustment, kind ], cents ] if cents }.to_h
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
