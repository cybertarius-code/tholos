# Coste mensual y anual de los recurrentes (US-0206): solo gastos activos
# (la nómina y las transferencias no son coste; lo pausado o cancelado no se
# paga), por moneda y sin conversión hasta F6. Las categorías hijas suman en
# su padre (ADR-0015). Se redondea al céntimo al final de cada suma.
module RecurringPayments
  class Summary
    REVIEW_PRIORITIES = %w[ cancel_soon cancel_now ].freeze

    # Una fila: qué agrupa (categoría raíz, prioridad o nil), moneda y coste
    Row = Data.define(:key, :currency, :monthly_cents, :yearly_cents, :count)

    def initialize(household)
      @household = household
    end

    def payments
      @payments ||= @household.recurring_payments.active.expense
        .includes(:account, category: :parent).by_next_due.to_a
    end

    def any?
      payments.any?
    end

    # Una fila por moneda
    def totals
      rows(payments.group_by(&:currency).transform_keys { |currency| [ nil, currency ] })
    end

    # Por categoría raíz (las hijas suman en su padre), de más a menos caro
    def by_category
      groups = payments.group_by { |payment| [ root_category(payment), payment.currency ] }
      rows(groups).sort_by { |row| [ -row.monthly_cents, row.key&.name.to_s ] }
    end

    # Por prioridad, en el orden de RecurringPayment::PRIORITIES; sin prioridad, al final
    def by_priority
      groups = payments.group_by { |payment| [ payment.priority, payment.currency ] }
      order = RecurringPayment::PRIORITIES + [ nil ]
      rows(groups).sort_by { |row| [ order.index(row.key), row.currency ] }
    end

    # "Cancelar pronto" y "Cancelar ya": las que hay que revisar
    def to_review
      payments.select { |payment| payment.priority.in?(REVIEW_PRIORITIES) }
    end

    private
      def root_category(payment)
        category = payment.category
        category&.parent || category
      end

      def rows(groups)
        groups.map do |(key, currency), group|
          monthly = group.sum(&:monthly_amount)
          Row.new(key: key, currency: currency, monthly_cents: round(monthly), yearly_cents: round(monthly * 12),
                  count: group.size)
        end
      end

      def round(amount)
        amount.round(half: :up).to_i
      end
  end
end
