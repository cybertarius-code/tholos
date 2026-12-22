# Valor del catálogo (PRD-F5 §5, US-0501): nombre, símbolo, ISIN, tipo, sector
# y moneda. La moneda es la de sus posiciones, operaciones y precios.
class Security < ApplicationRecord
  include ConstraintViolationErrors

  KINDS = %w[ stock etf mutual_fund index_fund bond crypto ].freeze
  ISIN_FORMAT = /\A[A-Z]{2}[A-Z0-9]{9}[0-9]\z/

  belongs_to :household
  # Un valor con posiciones no se borra (US-0501)
  has_many :holdings, dependent: :restrict_with_error
  # Ni con precios (US-0504)
  has_many :prices, dependent: :restrict_with_error

  enum :kind, KINDS.index_with(&:itself), validate: true

  constraint_error "securities_symbol_unique", :symbol, :taken
  constraint_error "securities_isin_unique", :isin, :taken
  # La moneda es la de sus posiciones: no cambia mientras las tenga
  constraint_error "holdings_security_currency_fk", :currency, :locked

  normalizes :name, with: ->(name) { name.squish }
  normalizes :symbol, with: ->(symbol) { symbol.squish.upcase.presence }
  normalizes :isin, with: ->(isin) { isin.delete(" ").upcase.presence }
  normalizes :sector, with: ->(sector) { sector.squish.presence }
  normalizes :currency, with: ->(currency) { currency.strip.upcase }

  validates :name, presence: true, length: { maximum: 100 }
  validates :symbol, length: { maximum: 20 }
  validates :isin, format: { with: ISIN_FORMAT }, allow_nil: true
  validates :sector, length: { maximum: 60 }
  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validate :currency_is_known

  before_validation :set_currency

  scope :ordered, -> { order(:name, :id) }

  # "Vanguard FTSE All-World (VWCE)"
  def label
    symbol ? "#{name} (#{symbol})" : name
  end

  private
    def set_currency
      self.currency = Household.where(id: household_id).pick(:base_currency) if currency.blank? && household_id
    end

    def currency_is_known
      return if currency.blank? || errors.include?(:currency)

      errors.add(:currency, :invalid) unless Money::Currency.find(currency)
    end
end
