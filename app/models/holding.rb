# Posición (PRD-F5 §5, US-0502): un valor en una cuenta de inversión. Su
# moneda es la del valor y la de la cuenta (la BD lo exige con FK compuestas).
# Cantidad, coste y ganancia realizada se derivan de sus operaciones
# (Holding::Position). A cero, `closed`; una compra nueva la reabre.
class Holding < ApplicationRecord
  include ConstraintViolationErrors

  STATUSES = %w[ open closed ].freeze
  # Cuentas desde las que se opera (US-0502)
  ACCOUNT_KINDS = %w[ investment other ].freeze

  belongs_to :household
  belongs_to :account
  belongs_to :security
  has_many :trades, dependent: :restrict_with_error

  enum :status, STATUSES.index_with(&:itself), default: :open, validate: true

  constraint_error "holdings_account_household_fk", :account_id, :invalid
  constraint_error "holdings_account_currency_fk", :account_id, :currency_mismatch
  constraint_error "holdings_security_household_fk", :security_id, :invalid
  constraint_error "holdings_security_currency_fk", :security_id, :currency_mismatch
  constraint_error "index_holdings_on_account_id_and_security_id", :security_id, :taken

  # Cantidad, coste y ganancia realizada a partir de las operaciones dadas
  # (ordenadas por fecha e id)
  def position(trades)
    Position.new(trades)
  end

  # Abre o cierra según la cantidad que queda (sin cargar las operaciones)
  def refresh_status!
    quantity = Trade.where(holding_id: id).sum(Arel.sql("CASE kind WHEN 'buy' THEN quantity ELSE -quantity END"))
    update_column(:status, quantity.zero? ? "closed" : "open")
  end
end
