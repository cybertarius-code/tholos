# Bien del hogar (PRD-F5 §5, US-0505): inmueble, vehículo, tecnología… Puede
# tener vinculado el préstamo que lo financia. La deuda ya cuenta como pasivo
# en su cuenta: el neto del bien (Asset::Summary) es solo informativo.
#
# En las rutas es `net_worth_asset`: `asset_path` ya es el helper de Rails para
# los ficheros de assets.
class Asset < ApplicationRecord
  include ConstraintViolationErrors

  CATEGORIES = %w[ property vehicle tech furniture jewelry other ].freeze
  USAGES = %w[ personal productive luxury ].freeze

  belongs_to :household
  belongs_to :loan_account, class_name: "Account", optional: true, inverse_of: :financed_assets
  # Su histórico de valor (US-0506) se borra con él
  has_many :valuations, dependent: :delete_all

  enum :category, CATEGORIES.index_with(&:itself), prefix: true, validate: true
  enum :usage, USAGES.index_with(&:itself), prefix: true, validate: { allow_nil: true }

  constraint_error "assets_precio_no_negativo", :purchase_price, :negative
  constraint_error "assets_loan_household_fk", :loan_account_id, :invalid
  constraint_error "assets_loan_currency_fk", :loan_account_id, :currency_mismatch

  normalizes :name, with: ->(name) { name.squish }
  normalizes :notes, with: ->(notes) { notes.strip.presence }
  normalizes :currency, with: ->(currency) { currency.strip.upcase }

  validates :name, presence: true, length: { maximum: 100 }
  validates :notes, length: { maximum: 1_000 }
  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validate :currency_is_known
  validate :currency_unchanged_with_valuations, on: :update
  validate :purchase_price_is_valid
  validate :loan_account_is_valid

  before_validation :set_currency
  before_validation :apply_purchase_price_input

  scope :ordered, -> { order(:name, :id) }

  # Lo usa el mensaje de error de :purchase_price
  def purchase_price
    purchase_price_cents
  end

  # Precio de compra del formulario, con coma decimal ("12.000", "799,90"); vacío = sin precio
  def purchase_price_input
    return @purchase_price_input if defined?(@purchase_price_input)

    format("%.2f", purchase_price_cents.to_d / 100).tr(".", ",") if purchase_price_cents
  end

  def purchase_price_input=(value)
    @purchase_price_input = value.to_s.strip
  end

  private
    def set_currency
      self.currency = Household.where(id: household_id).pick(:base_currency) if currency.blank? && household_id
    end

    def apply_purchase_price_input
      return unless defined?(@purchase_price_input)

      amount = Transaction.parse_amount_input(@purchase_price_input)
      self.purchase_price_cents = amount && (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    def purchase_price_is_valid
      if purchase_price_cents.nil?
        errors.add(:purchase_price, :not_a_number) if defined?(@purchase_price_input) && @purchase_price_input.present?
      elsif purchase_price_cents.negative?
        errors.add(:purchase_price, :negative)
      end
    end

    # Solo un préstamo del hogar, en la moneda del bien
    def loan_account_is_valid
      return if loan_account_id.nil?

      account = Account.find_by(id: loan_account_id, household_id: household_id)
      if account.nil?
        errors.add(:loan_account_id, :invalid)
      elsif !account.loan?
        errors.add(:loan_account_id, :not_loan)
      elsif account.currency != currency
        errors.add(:loan_account_id, :currency_mismatch)
      end
    end

    # Las valoraciones están en la moneda del bien: cambiarla las falsearía
    def currency_unchanged_with_valuations
      errors.add(:currency, :locked) if currency_changed? && valuations.exists?
    end

    def currency_is_known
      return if currency.blank? || errors.include?(:currency)

      errors.add(:currency, :invalid) unless Money::Currency.find(currency)
    end
end
