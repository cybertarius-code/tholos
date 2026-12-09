# Próximos vencimientos de los pagos recurrentes (US-0202), sin generar nada.
#
# Junta dos fuentes:
# - Los movimientos programados sin registrar del rango, que el job ya generó
#   (hasta hoy + la antelación del hogar), también los de pagos pausados o
#   cancelados: siguen pendientes en el libro mayor. Sin `from`, entran todos
#   los vencidos, por antiguos que sean.
# - Las ocurrencias que aún no tienen movimiento (desde next_due_on), calculadas
#   en memoria con el calendario del pago; solo de los pagos activos.
#
# En una transferencia solo el lado de salida lleva recurring_payment_id: un
# vencimiento por transferencia, no dos.
module RecurringPayments
  class Upcoming
    Item = Data.define(:date, :recurring_payment, :transaction, :today) do
      delegate :name, :currency, :flow, :expense?, :income?, :transfer?, to: :recurring_payment

      # Con signo: el gasto en negativo; el ingreso y la transferencia en positivo.
      # Si ya hay movimiento, su importe (el estimado puede haberse editado)
      def amount_cents
        return recurring_payment.signed_amount_cents unless transaction

        transfer? ? transaction.amount_cents.abs : transaction.amount_cents
      end

      def days_until
        (date - today).to_i
      end

      def overdue?
        date < today
      end

      # Se puede registrar desde la tarjeta: el movimiento programado, o la
      # próxima ocurrencia aún sin generar ("generar y registrar")
      def payable?
        transaction.present? || (date == recurring_payment.next_due_on && recurring_payment.next_occurrence_pending?)
      end

      def generated?
        transaction.present?
      end
    end

    attr_reader :from, :to, :today

    # recurring_payment: solo los de ese pago (su ficha)
    # accounts, categories: las del hogar si ya están cargadas (el dashboard),
    # para no volver a pedirlas
    def initialize(household, to:, from: nil, today: Date.current, recurring_payment: nil, accounts: nil, categories: nil)
      @household = household
      @recurring_payment = recurring_payment
      @from = from
      @to = to
      @today = today
      @available = [ *accounts, *categories ]
    end

    # Por fecha (los vencidos, primero) y nombre
    def items
      @items ||= (scheduled_items + pending_items).sort_by { |item| [ item.date, item.name, item.recurring_payment.id ] }
    end

    def by_date
      items.group_by(&:date)
    end

    # Periodos de prueba que acaban pronto (US-0208). Sin filtro de pago salen
    # de los activos ya cargados (mismo criterio que RecurringPayment.trials_ending),
    # sin otra consulta: el dashboard va justo de consultas (US-0410)
    def trials_ending
      @trials_ending ||= if @recurring_payment
        @household.recurring_payments.trials_ending(today).to_a
      else
        window = today..(today + RecurringPayment::TRIAL_WARNING_DAYS)
        active_payments.select { |payment| payment.priority_trial? && window.cover?(payment.trial_ends_on) }
          .sort_by { |payment| [ payment.trial_ends_on, payment.name ] }
      end
    end

    # { "EUR" => { outgoing: -1399, incoming: 250000, transfers: 30000 } }: lo
    # que sale, lo que entra y lo que se mueve entre cuentas (ni gasto ni ingreso)
    def totals
      items.group_by(&:currency).transform_values do |currency_items|
        { outgoing: sum(currency_items.select(&:expense?)),
          incoming: sum(currency_items.select(&:income?)),
          transfers: sum(currency_items.select(&:transfer?)) }
      end
    end

    private
      def scheduled_items
        scheduled = @household.transactions.scheduled.where.not(recurring_payment_id: nil).where(date: from..to)
        scheduled = scheduled.where(recurring_payment_id: @recurring_payment.id) if @recurring_payment
        scheduled = scheduled.to_a
        # Los pagos activos ya cargados sirven; solo se piden los pausados o cancelados
        preload(scheduled, { recurring_payment: %i[ account to_account category ] }, available: active_payments)
        scheduled.map do |transaction|
          Item.new(date: transaction.date, recurring_payment: transaction.recurring_payment,
                   transaction: transaction, today: today)
        end
      end

      def pending_items
        active_payments.flat_map do |payment|
          # Como el job: lo de hace más de MAX_OVERDUE_DAYS no se genera, ni lo saltado
          start = [ payment.next_due_on, from, today - RecurringPayment::MAX_OVERDUE_DAYS ].compact.max
          payment.occurrences_between(start, to).reject { |day| payment.skipped?(day) || payment.in_trial?(day) }.map do |day|
            Item.new(date: day, recurring_payment: payment, transaction: nil, today: today)
          end
        end
      end

      def sum(items)
        items.sum(&:amount_cents)
      end

      def active_payments
        @active_payments ||= begin
          payments = @household.recurring_payments.active.includes(:skips)
          payments = payments.where(id: @recurring_payment.id) if @recurring_payment
          payments.to_a.tap { |list| preload(list, %i[ account to_account category ]) }
        end
      end

      # Precarga con lo que ya hay en memoria (Preloader con available_records)
      def preload(records, associations, available: [])
        ActiveRecord::Associations::Preloader.new(records: records, associations: associations,
                                                  available_records: [ *@available, *available ]).call
      end
  end
end
