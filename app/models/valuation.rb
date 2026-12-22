# Valor de un bien en una fecha (PRD-F5 §5, US-0506), en la moneda del bien.
# Una por bien y día: registrar otra el mismo día la corrige.
class Valuation < ApplicationRecord
  include ConstraintViolationErrors

  belongs_to :asset

  constraint_error "index_valuations_on_asset_id_and_date", :date, :taken
  constraint_error "valuations_valor_no_negativo", :value, :negative

  validates :date, presence: true
  validate :value_is_valid

  before_validation :apply_value_input

  scope :recent_first, -> { order(date: :desc) }

  # Última valoración con fecha ≤ on de cada bien, en una consulta (DISTINCT
  # ON): { asset_id => Valuation }
  def self.latest_for(asset_ids, on: Date.current)
    return {} if asset_ids.empty?

    where(asset_id: asset_ids).where(date: ..on)
      .select("DISTINCT ON (asset_id) valuations.*").order(:asset_id, date: :desc)
      .index_by(&:asset_id)
  end

  # Lo usa el mensaje de error de :value
  def value
    value_cents
  end

  # Valor del formulario en positivo, con coma decimal ("230.000")
  def value_input
    return @value_input if defined?(@value_input)

    format("%.2f", value_cents.to_d / 100).tr(".", ",") if value_cents
  end

  def value_input=(value)
    @value_input = value.to_s.strip
  end

  private
    def apply_value_input
      return unless defined?(@value_input)

      amount = Transaction.parse_amount_input(@value_input)
      self.value_cents = amount && (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    def value_is_valid
      if value_cents.nil?
        errors.add(:value, defined?(@value_input) && @value_input.present? ? :not_a_number : :blank)
      elsif value_cents.negative?
        errors.add(:value, :negative)
      end
    end
end
