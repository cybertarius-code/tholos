# Operación de compra o venta (PRD-F5 §5, US-0502) sobre una posición. Guarda
# el importe bruto del extracto (cantidad × precio) y la comisión; el precio
# unitario se deriva. La moneda es la del valor.
#
# - Al crearla se busca o se crea la posición de esa cuenta y ese valor: la
#   cuenta tiene que ser de inversión (u "otra"), abierta, del hogar y en la
#   moneda del valor (PRD-F5 §10.2).
# - La cantidad acumulada por fecha (e id dentro del día) nunca baja de 0, al
#   crear, editar o borrar.
# - Cada operación tiene su movimiento de efectivo conciliado en la cuenta
#   (ADR-0020): compra −(importe + comisión), venta +(importe − comisión). No es
#   ingreso ni gasto. Si el neto es cero, no hay movimiento.
class Trade < ApplicationRecord
  include ConstraintViolationErrors

  KINDS = %w[ buy sell ].freeze
  QUANTITY_SCALE = 8
  SIGNED_QUANTITY = Arel.sql("CASE kind WHEN 'buy' THEN quantity ELSE -quantity END")

  belongs_to :holding
  # El movimiento de efectivo en la cuenta (ADR-0020)
  belongs_to :movement, class_name: "Transaction", foreign_key: :transaction_id, optional: true, inverse_of: :investment_trade

  enum :kind, KINDS.index_with(&:itself), default: :buy, validate: true

  # Para crearla: el hogar, la cuenta y el valor (la posición se busca o se crea)
  attr_accessor :household
  attribute :account_id, :integer
  attribute :security_id, :integer

  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :date, presence: true
  validates :notes, length: { maximum: 1_000 }
  validate :quantity_is_valid
  validate :amounts_are_valid
  validate :holding_is_valid, on: :create
  validate :position_never_negative

  before_validation :assign_holding, on: :create
  before_validation :apply_inputs
  before_destroy :ensure_position_without_it
  after_save :sync_movement
  after_save :refresh_holding
  after_destroy :remove_movement_and_holding

  scope :chronological, -> { order(:date, :id) }

  # "0,5", "1.234,5", "0.005": con coma, la coma es decimal y los puntos de
  # miles; sin coma, un solo punto es decimal (cripto: "0.005"). BigDecimal o nil.
  def self.parse_quantity(value)
    text = value.to_s.delete(" ")
    return if text.blank?

    text = text.include?(",") ? text.delete(".").tr(",", ".") : (text.count(".") > 1 ? text.delete(".") : text)
    BigDecimal(text, exception: false)
  end

  # Unidades de cada posición en una fecha, en una consulta: { holding_id => cantidad }
  def self.quantities_for(holding_ids, on: Date.current)
    where(holding_id: holding_ids).where(date: ..on).group(:holding_id).sum(SIGNED_QUANTITY)
  end

  # Inputs del formulario: cantidad con decimales, importe y comisión en positivo
  %i[ quantity amount fee ].each do |name|
    define_method(:"#{name}_input=") { |value| instance_variable_set(:"@#{name}_input", value.to_s.strip) }
  end

  def quantity_input
    return @quantity_input if defined?(@quantity_input)

    quantity && self.class.format_quantity(quantity)
  end

  def amount_input
    return @amount_input if defined?(@amount_input)

    format_cents(amount_cents) if amount_cents
  end

  def fee_input
    return @fee_input if defined?(@fee_input)

    format_cents(fee_cents) if fee_cents&.positive?
  end

  # "10", "0,5", "0,00012345"
  def self.format_quantity(quantity)
    quantity.to_d.round(QUANTITY_SCALE).to_s("F").sub(/\.0\z/, "").tr(".", ",")
  end

  # Los usan los mensajes de error de :amount y :fee
  def amount
    amount_cents
  end

  def fee
    fee_cents
  end

  # Precio unitario derivado, en céntimos (BigDecimal)
  def unit_price_cents
    amount_cents.to_d / quantity if quantity&.positive?
  end

  # Efectivo de la cuenta: compra −(importe + comisión), venta +(importe − comisión)
  def cash_cents
    buy? ? -(amount_cents + fee_cents) : amount_cents - fee_cents
  end

  private
    def format_cents(cents)
      format("%.2f", cents.to_d / 100).tr(".", ",")
    end

    def assign_holding
      return if holding_id || household.nil?

      account = household.accounts.find_by(id: account_id)
      security = household.securities.find_by(id: security_id)
      return unless account && security

      self.holding = Holding.find_or_initialize_by(account_id: account.id, security_id: security.id) do |new_holding|
        new_holding.household_id = household.id
        new_holding.currency = security.currency
      end
      @account = account
      @security = security
    end

    def apply_inputs
      if defined?(@quantity_input)
        parsed = self.class.parse_quantity(@quantity_input)
        self.quantity = parsed&.round(QUANTITY_SCALE)
      end
      self.amount_cents = cents_from(@amount_input) if defined?(@amount_input)
      self.fee_cents = @fee_input.blank? ? 0 : cents_from(@fee_input) if defined?(@fee_input)
    end

    def cents_from(text)
      amount = Transaction.parse_amount_input(text)
      (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount
    end

    def quantity_is_valid
      if quantity.nil?
        errors.add(:quantity, defined?(@quantity_input) && @quantity_input.present? ? :not_a_number : :blank)
      elsif quantity <= 0
        errors.add(:quantity, :must_be_positive)
      end
    end

    def amounts_are_valid
      if amount_cents.nil?
        errors.add(:amount, defined?(@amount_input) && @amount_input.present? ? :not_a_number : :blank)
      elsif amount_cents.negative?
        errors.add(:amount, :negative)
      end
      if fee_cents.nil?
        errors.add(:fee, :not_a_number)
      elsif fee_cents.negative?
        errors.add(:fee, :negative)
      end
    end

    # Sin hogar (creada sobre una posición ya existente, en los specs) no se comprueba
    def holding_is_valid
      return if household.nil?

      account = @account || household&.accounts&.find_by(id: account_id)
      security = @security || household&.securities&.find_by(id: security_id)
      errors.add(:account_id, :blank) unless account
      errors.add(:security_id, :blank) unless security
      return unless account && security

      if Holding::ACCOUNT_KINDS.exclude?(account.kind)
        errors.add(:account_id, :not_investment)
      elsif account.closed?
        errors.add(:account_id, :closed)
      elsif account.currency != security.currency
        errors.add(:account_id, :currency_mismatch, currency: security.currency)
      end
    end

    # Recorre las operaciones de la posición por fecha e id con esta ya
    # aplicada (nueva o editada): la cantidad no puede quedar en negativo
    def position_never_negative
      return if quantity.nil? || quantity <= 0 || date.nil? || errors.include?(:quantity)

      day = first_negative_day(include_self: true)
      errors.add(:quantity, :exceeds_position, date: I18n.l(day)) if day
    end

    def ensure_position_without_it
      return unless (day = first_negative_day(include_self: false))

      errors.add(:base, :position_would_go_negative, date: I18n.l(day))
      throw :abort
    end

    def first_negative_day(include_self:)
      rows = holding_id ? Trade.where(holding_id: holding_id).where.not(id: id).pluck(:id, :date, :kind, :quantity) : []
      # Una nueva va la última de su día
      rows << [ id || Float::INFINITY, date, kind, quantity ] if include_self
      running = BigDecimal("0")
      rows.sort_by { |row_id, day, _, _| [ day, row_id ] }.each do |_, day, row_kind, row_quantity|
        running += row_kind == "buy" ? row_quantity : -row_quantity
        return day if running.negative?
      end
      nil
    end

    # Crea, actualiza o borra el movimiento de efectivo (ADR-0020)
    def sync_movement
      current = Transaction.find_by(id: transaction_id) if transaction_id
      if cash_cents.zero?
        return unless current

        update_column(:transaction_id, nil)
        current.destroy!
      elsif current
        current.update!(amount_cents: cash_cents, date: date, payee: movement_payee)
      else
        record = Transaction.create!(household_id: holding_record.household_id, account_id: holding_record.account_id,
                                     amount_cents: cash_cents, date: date, status: :cleared, trade: true,
                                     payee: movement_payee)
        update_column(:transaction_id, record.id)
      end
    end

    # "Compra de VWCE", "Venta de Bitcoin"
    def movement_payee
      security = @security || Security.find(holding_record.security_id)
      I18n.t("trades.movement_payee.#{kind}", security: security.symbol || security.name).truncate(120)
    end

    def refresh_holding
      holding_record.refresh_status!
    end

    def remove_movement_and_holding
      Transaction.find_by(id: transaction_id)&.destroy!
      if Trade.where(holding_id: holding_id).exists?
        holding_record.refresh_status!
      else
        holding_record.destroy!
      end
    end

    # Sin pasar por la asociación si no está cargada (strict_loading)
    def holding_record
      return holding if association(:holding).loaded?

      @holding_record = nil unless @holding_record&.id == holding_id
      @holding_record ||= Holding.find(holding_id)
    end
end
