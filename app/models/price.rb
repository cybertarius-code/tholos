# Precio de un valor en una fecha (PRD-F5 §5, US-0504), en la moneda del
# valor. Uno por valor y día: registrar otro el mismo día lo corrige. Precios
# con más de dos decimales se redondean al céntimo (PRD-F5 §9, riesgo aceptado).
class Price < ApplicationRecord
  include ConstraintViolationErrors

  SOURCES = %w[ manual ].freeze

  belongs_to :security

  constraint_error "index_prices_on_security_id_and_date", :date, :taken
  constraint_error "prices_precio_no_negativo", :price, :negative

  validates :date, presence: true
  validates :source, inclusion: { in: SOURCES }
  validate :price_is_valid

  before_validation :apply_price_input

  scope :recent_first, -> { order(date: :desc) }

  # Último precio con fecha ≤ on de cada valor, en una consulta (DISTINCT ON):
  # { security_id => Price }
  def self.latest_for(security_ids, on: Date.current)
    return {} if security_ids.empty?

    where(security_id: security_ids).where(date: ..on)
      .select("DISTINCT ON (security_id) prices.*").order(:security_id, date: :desc)
      .index_by(&:security_id)
  end

  # Lo usa el mensaje de error de :price
  def price
    price_cents
  end

  # Precio del formulario en positivo, con coma decimal ("101,25")
  def price_input
    return @price_input if defined?(@price_input)

    format("%.2f", price_cents.to_d / 100).tr(".", ",") if price_cents
  end

  def price_input=(value)
    @price_input = value.to_s.strip
  end

  private
    def apply_price_input
      return unless defined?(@price_input)

      amount = Transaction.parse_amount_input(@price_input)
      self.price_cents = amount && (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    def price_is_valid
      if price_cents.nil?
        errors.add(:price, defined?(@price_input) && @price_input.present? ? :not_a_number : :blank)
      elsif price_cents.negative?
        errors.add(:price, :negative)
      end
    end
end
