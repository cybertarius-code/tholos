# Aportación a una meta o hucha (PRD-F4 §5, US-0406): dinero etiquetado que no
# sale de ninguna cuenta. Con signo: positiva suma, negativa es una retirada.
#
# Puede enlazarse a un movimiento real del hogar en la moneda de la meta (una
# sola vez: transaction_id es único). Sin importe, toma el del movimiento con
# su signo: la entrada de una transferencia al ahorro es una aportación y un
# gasto pagado con la hucha, una retirada. El movimiento no cambia.
class Contribution < ApplicationRecord
  include ConstraintViolationErrors

  belongs_to :goal
  # transaction choca con ActiveRecord::Base#transaction
  belongs_to :linked_transaction, class_name: "Transaction", foreign_key: :transaction_id, optional: true,
    inverse_of: :contribution

  monetize :amount_cents, with_model_currency: :currency

  constraint_error "contributions_importe_no_cero", :amount, :cannot_be_zero
  constraint_error "index_contributions_on_transaction_id", :transaction_id, :taken

  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :date, presence: true
  validate :amount_is_valid
  validate :goal_takes_contributions, on: :create
  validate :transaction_is_valid, if: :transaction_id?

  before_validation :apply_amount_input
  before_validation :defaults_from_transaction
  after_save :forget_amount_input
  after_commit :complete_goal, on: %i[ create update ]

  scope :recent_first, -> { order(date: :desc, id: :desc) }

  # Movimientos que se pueden enlazar a una meta: reales (no programados), del
  # hogar y en su moneda, sin ajustes, de una transferencia solo la entrada y
  # sin enlazar todavía
  def self.linkable_transactions(goal)
    Transaction.actual.where(household_id: goal.household_id, currency: goal.currency, adjustment: false, trade: false)
      .where("transfer_id IS NULL OR amount_cents > 0")
      .where.not(id: where.not(transaction_id: nil).select(:transaction_id))
  end

  def currency
    goal&.currency
  end

  # Importe del formulario con signo: "50", "-50", "−600,00"
  def amount_input
    return @amount_input if defined?(@amount_input)
    return if amount_cents.nil?

    format("%.2f", amount_cents.to_d / 100).tr(".", ",")
  end

  def amount_input=(value)
    @amount_input = value.to_s.strip
  end

  private
    def parsed_amount_input
      text = @amount_input.to_s.tr("−", "-").delete(" ")
      negative = text.start_with?("-")
      amount = Transaction.parse_amount_input(text.delete_prefix("-").delete_prefix("+"))
      amount && (negative ? -amount : amount)
    end

    def apply_amount_input
      return unless defined?(@amount_input) && @amount_input.present?
      return unless (amount = parsed_amount_input)

      self.amount_cents = (amount * subunit_to_unit).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    # Sin importe ni fecha, los del movimiento enlazado; sin movimiento, hoy
    def defaults_from_transaction
      movement = transaction_record
      self.amount_cents = movement.amount_cents if movement && amount_cents.nil? && @amount_input.blank?
      self.date ||= movement&.date || Date.current
    end

    def forget_amount_input
      remove_instance_variable(:@amount_input) if defined?(@amount_input)
    end

    def amount_is_valid
      if defined?(@amount_input) && @amount_input.present? && parsed_amount_input.nil?
        errors.add(:amount, :not_a_number)
      elsif amount_cents.nil?
        errors.add(:amount, :blank)
      elsif amount_cents.zero?
        errors.add(:amount, :cannot_be_zero)
      end
    end

    # Con la fuente "cuenta" las aportaciones no cuentan: no se registran
    def goal_takes_contributions
      errors.add(:goal, :follows_account) if goal && !goal.from_contributions?
    end

    def transaction_is_valid
      movement = transaction_record
      if movement.nil? || movement.household_id != goal&.household_id
        errors.add(:transaction_id, :invalid)
      elsif movement.currency != goal.currency
        errors.add(:transaction_id, :currency_mismatch)
      elsif movement.scheduled?
        errors.add(:transaction_id, :scheduled)
      elsif movement.adjustment? || movement.trade? || (movement.transfer? && movement.amount_cents.negative?)
        errors.add(:transaction_id, :not_linkable)
      end
    end

    def transaction_record
      return if transaction_id.nil?
      return linked_transaction if association(:linked_transaction).loaded? && linked_transaction&.id == transaction_id

      @transaction_record = nil if @transaction_record&.id != transaction_id
      @transaction_record ||= Transaction.find_by(id: transaction_id)
    end

    # La meta se completa sola al llegar al 100 % (US-0403)
    def complete_goal
      Goal.complete_reached!(Goal.with_contributed.where(id: goal_id).to_a)
    end

    def subunit_to_unit
      (Money::Currency.find(currency.to_s) || Money.default_currency).subunit_to_unit
    end
end
