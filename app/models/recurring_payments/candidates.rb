# Cargos que se repiten cada mes y no están dados de alta como recurrentes
# (US-0609). Solo propone: nada se crea hasta que el usuario pulsa "Crear".
#
# Candidato = el mismo beneficiario y cuenta, al menos 3 cargos seguidos con 28 a
# 33 días entre uno y otro e importes parecidos, y el último reciente. Las
# compras habituales (cada semana, o de importe variable) no cumplen.
module RecurringPayments
  class Candidates
    MONTHS = 6
    MIN_CHARGES = 3
    GAP_DAYS = (28..33)
    # Pasado este tiempo desde el último cargo, la suscripción ya no sigue viva
    MAX_SILENCE_DAYS = 40
    # Entre el menor y el mayor importe de un grupo: ± 10 % sobre el del medio
    AMOUNT_SPREAD = Rational(110, 90)
    # Un pago dado de alta cubre el cargo si vence casi el mismo día del mes
    DUE_DAY_MARGIN = 3

    Charge = Data.define(:account_id, :payee, :amount_cents, :date, :category_id, :currency)

    # Lo que se propone, con los datos del último cargo
    Candidate = Data.define(:payee_key, :last, :count, :next_due_on) do
      delegate :amount_cents, :currency, :account_id, :category_id, to: :last

      def name
        (BankStatements.suggested_pattern(last.payee) || last.payee).truncate(100, omission: "")
      end

      # Para abrir el alta rellena
      def attributes
        { flow: "expense", name: name, amount_input: format("%.2f", amount_cents.to_d / 100).tr(".", ","), account_id: account_id,
          category_id: category_id, frequency: "monthly", starts_on: next_due_on.iso8601 }.compact
      end
    end

    # Sin tarjeta, fechas ni identificadores, que cambian en cada cargo
    def self.key_for(payee)
      CategorizationRule.normalize(BankStatements.suggested_pattern(payee) || payee)
    end

    def self.similar?(one, other)
      low, high = [ one, other ].minmax
      high <= low * AMOUNT_SPREAD
    end

    def initialize(household, today: Date.current)
      @household = household
      @today = today
    end

    # Por próxima fecha
    def all
      @all ||= charges.group_by { |charge| [ charge.account_id, self.class.key_for(charge.payee) ] }
        .flat_map { |(_, key), list| candidates_in(key, list) }
        .then { |found| found.any? ? found.reject { |candidate| dismissed?(candidate) || covered?(candidate) } : [] }
        .sort_by { |candidate| [ candidate.next_due_on, candidate.name ] }
    end

    private
      # Una consulta: gastos reales sin pago recurrente, de cuentas abiertas
      def charges
        columns = %w[ account_id payee amount_cents date category_id currency ].map { |column| "transactions.#{column}" }
        @household.transactions.actual.income_and_expense.joins(:account).merge(Account.open)
          .where(recurring_payment_id: nil, amount_cents: ...0, date: (@today << MONTHS)..@today)
          .where.not(payee: [ nil, "" ]).order(:date, :id).pluck(*columns)
          .map { |account_id, payee, cents, *rest| Charge.new(account_id, payee, -cents, *rest) }
      end

      def candidates_in(key, list)
        return [] if key.blank? || list.size < MIN_CHARGES

        runs = by_amount(list).map { |group| monthly_run(group) }
          .select { |run| run.size >= MIN_CHARGES && (@today - run.last.date) <= MAX_SILENCE_DAYS }
        # Si la mayoría de sus cargos no son mensuales, es una tienda y no una suscripción
        return [] if runs.sum(&:size) * 2 < list.size

        runs.map { |run| Candidate.new(key, run.last, run.size, next_due_on(run.map(&:date))) }
      end

      # Dos suscripciones del mismo beneficiario se separan por el importe
      def by_amount(list)
        list.sort_by(&:amount_cents).each_with_object([]) do |charge, groups|
          if groups.any? && self.class.similar?(groups.last.first.amount_cents, charge.amount_cents)
            groups.last << charge
          else
            groups << [ charge ]
          end
        end
      end

      # Los últimos cargos seguidos con un mes entre uno y otro
      def monthly_run(group)
        group.sort_by(&:date).slice_when { |one, other| !GAP_DAYS.cover?((other.date - one.date).to_i) }.to_a.last
      end

      # Un cargo del 31 cae el 28 en febrero: la próxima vuelve al 31
      def next_due_on(dates)
        last = dates.last
        day = last == last.end_of_month ? dates.map(&:day).max : last.day
        (1..).lazy.map { |months| last >> months }.map { |date| date.change(day: [ day, date.end_of_month.day ].min) }
          .find { |date| date >= @today }
      end

      def dismissed?(candidate)
        @dismissed ||= RecurringCandidateDismissal.where(household_id: @household.id).pluck(:payee_key, :amount_cents)
        @dismissed.any? { |key, cents| key == candidate.payee_key && self.class.similar?(cents, candidate.amount_cents) }
      end

      # Ya hay un pago, activo o en pausa, de importe parecido y con el mismo
      # nombre, o de la misma cuenta y casi el mismo día. Uno cancelado que se
      # sigue cobrando sí se propone.
      def covered?(candidate)
        @payments ||= @household.recurring_payments.expense.where(status: %w[ active paused ])
          .pluck(:account_id, :name, :amount_cents, :next_due_on)
          .map { |account_id, name, cents, due_on| [ account_id, self.class.key_for(name), cents, due_on ] }

        @payments.any? do |account_id, key, cents, due_on|
          self.class.similar?(cents, candidate.amount_cents) &&
            (same_name?(key, candidate.payee_key) || (account_id == candidate.account_id && near_day?(due_on, candidate.next_due_on)))
        end
      end

      def same_name?(one, other)
        one.present? && (one.include?(other) || other.include?(one))
      end

      # Días del mes, dando la vuelta: el 31 y el 1 están a un día
      def near_day?(one, other)
        distance = (one.day - other.day).abs
        [ distance, 31 - distance ].min <= DUE_DAY_MARGIN
      end
  end
end
