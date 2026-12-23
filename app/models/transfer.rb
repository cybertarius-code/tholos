# Transferencia entre dos cuentas propias (ADR-0004): dos movimientos, uno de
# salida y otro de entrada, que apuntan aquí con transactions.transfer_id. No
# llevan categoría y no cuentan como ingreso ni gasto (ADR-0014); el pago de la
# tarjeta de crédito es una transferencia corriente → tarjeta.
#
# La BD garantiza como mucho una salida y una entrada (transactions_un_lado_por_signo)
# y que un lado no lleve categoría (transactions_un_solo_tipo). El resto del
# invariante vive aquí: exactamente dos lados de signo contrario, misma fecha,
# mismo hogar y cuentas distintas y abiertas. Con la misma moneda, los importes
# son opuestos; con monedas distintas, cada lado lleva el suyo, el real de cada
# extracto (US-0611, ADR-0021), y el cambio aplicado se calcula y no se guarda.
# Crear, editar y borrar ocurren en una única transacción de BD.
#
# El formulario trabaja con atributos virtuales (cuentas, importes, fecha y
# notas); antes de validar se copian a los dos lados. `amount` es lo que sale y
# `to_amount` lo que llega, los dos en positivo.
class Transfer < ApplicationRecord
  belongs_to :household
  has_many :legs, class_name: "Transaction", inverse_of: :transfer,
    autosave: true, validate: false, dependent: :destroy

  attr_writer :from_account_id, :to_account_id, :date, :notes, :status, :recurring_payment_id

  validate :inputs_are_valid
  validate :legs_are_valid

  # Crea la transferencia y sus dos lados, o nada. Lanza RecordInvalid.
  # La usan el formulario, la importación (US-0114) y los pagos recurrentes
  # (US-0203: los dos lados programados; solo la salida lleva el pago, porque
  # el índice único (pago, fecha) no admite los dos).
  # to_amount_cents: lo que llega, solo si las cuentas tienen distinta moneda.
  def self.record!(household:, from:, to:, amount_cents:, date:, to_amount_cents: nil, notes: nil, status: :cleared, recurring_payment_id: nil)
    transfer = new(household: household, from_account_id: from&.id, to_account_id: to&.id,
                   amount_cents: amount_cents, to_amount_cents: to_amount_cents, date: date, notes: notes, status: status,
                   recurring_payment_id: recurring_payment_id)
    transfer.save!
    transfer
  end

  # Savepoint: si falla el segundo lado no queda nada, tampoco dentro de una
  # transacción exterior (importación, tests)
  def save(**)
    transaction(requires_new: true) { super }
  rescue ActiveRecord::RecordInvalid
    errors.add(:base, :invalid_legs) if errors.empty?
    false
  end

  def save!(**)
    transaction(requires_new: true) { super }
  end

  def outflow
    legs.detect { |leg| leg.amount_cents.to_i.negative? }
  end

  def inflow
    legs.detect { |leg| leg.amount_cents.to_i.positive? }
  end

  # El otro lado de un movimiento de esta transferencia
  def counterpart_of(leg)
    legs.detect { |other| other.id != leg.id }
  end

  def from_account_id
    (defined?(@from_account_id) ? @from_account_id : outflow&.account_id).presence&.to_i
  end

  def to_account_id
    (defined?(@to_account_id) ? @to_account_id : inflow&.account_id).presence&.to_i
  end

  def date
    value = defined?(@date) ? @date : inflow&.date
    value.is_a?(String) ? Date.iso8601(value) : value
  rescue Date::Error
    nil
  end

  def notes
    defined?(@notes) ? @notes.to_s.strip.presence : inflow&.notes
  end

  # Lo que sale, en positivo y en la moneda de la cuenta de origen
  def amount_cents
    return @amount_cents if defined?(@amount_cents)
    return amount_input_cents if defined?(@amount_input)

    outflow&.amount_cents&.abs
  end

  def amount_cents=(value)
    remove_instance_variable(:@amount_input) if defined?(@amount_input)
    @amount_cents = value&.to_i
  end

  def amount
    Money.new(amount_cents, currency) if amount_cents
  end

  # Importe del formulario, en positivo y con coma decimal
  def amount_input
    return @amount_input if defined?(@amount_input)

    format_input(amount_cents, currency)
  end

  def amount_input=(value)
    remove_instance_variable(:@amount_cents) if defined?(@amount_cents)
    @amount_input = value.to_s.strip
  end

  # Lo que llega, en positivo y en la moneda de la cuenta de destino. Con la
  # misma moneda es lo mismo que sale, aunque se haya indicado otra cosa.
  def to_amount_cents
    return amount_cents unless cross_currency?
    return @to_amount_cents if @to_amount_cents
    return input_cents(@to_amount_input, to_currency) if defined?(@to_amount_input)

    # Al editar solo se conserva si ya era una transferencia entre estas monedas
    inflow.amount_cents if inflow && inflow.currency == to_currency && outflow&.currency == currency
  end

  def to_amount_cents=(value)
    remove_instance_variable(:@to_amount_input) if defined?(@to_amount_input)
    @to_amount_cents = value&.to_i
  end

  def to_amount
    Money.new(to_amount_cents, to_currency) if to_amount_cents
  end

  def to_amount_input
    return @to_amount_input if defined?(@to_amount_input)

    format_input(to_amount_cents, to_currency) if cross_currency?
  end

  def to_amount_input=(value)
    @to_amount_cents = nil
    @to_amount_input = value.to_s.strip
  end

  # Cuentas de distinta moneda: hacen falta los dos importes
  def cross_currency?
    currency.present? && to_currency.present? && currency != to_currency
  end

  # Cambio aplicado: cuántas unidades de la moneda de destino da una de la de origen
  def rate
    return unless cross_currency? && amount_cents.to_i.positive? && to_amount_cents.to_i.positive?

    to_amount.to_d / amount.to_d
  end

  def from_account
    account_record(from_account_id)
  end

  def to_account
    account_record(to_account_id)
  end

  def currency
    from_account&.currency || outflow&.currency
  end

  def to_currency
    to_account&.currency || inflow&.currency
  end

  private
    # Sin pasar por asociaciones: con strict_loading no se cargan perezosamente
    def account_record(id)
      return if id.nil?

      @account_records ||= {}
      @account_records[id] ||= Account.find_by(id: id, household_id: household_id)
    end

    def amount_input_cents
      input_cents(@amount_input, currency)
    end

    def input_cents(text, code)
      amount = Transaction.parse_amount_input(text)
      (amount.abs * subunit_to_unit(code)).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount
    end

    def format_input(cents, code)
      return if cents.nil?

      units = subunit_to_unit(code)
      format("%.#{Math.log10(units).round}f", cents.to_d / units).tr(".", ",")
    end

    def inputs_are_valid
      validate_amount
      validate_account(:from_account_id, from_account, outflow&.account_id)
      validate_account(:to_account_id, to_account, inflow&.account_id)
      errors.add(:date, :blank) if date.nil?
      return if errors.include?(:from_account_id) || errors.include?(:to_account_id)

      errors.add(:to_account_id, :same_as_from) if from_account_id == to_account_id
      validate_to_amount if cross_currency?
    end

    def validate_amount
      if defined?(@amount_input) && Transaction.parse_amount_input(@amount_input).nil?
        errors.add(:amount, @amount_input.blank? ? :blank : :not_a_number)
      elsif !amount_cents.to_i.positive?
        errors.add(:amount, :must_be_positive)
      end
    end

    def validate_to_amount
      if to_amount_cents.nil?
        errors.add(:to_amount, @to_amount_input.present? ? :not_a_number : :blank)
      elsif !to_amount_cents.positive?
        errors.add(:to_amount, :must_be_positive)
      end
    end

    # Una cuenta cerrada solo se rechaza al crear o al cambiar a ella, igual que
    # en Transaction: editar la nota de una transferencia antigua sigue pudiéndose
    def validate_account(attribute, account, current_id)
      if account.nil?
        errors.add(attribute, public_send(attribute).nil? ? :blank : :invalid)
      elsif account.closed? && account.id != current_id
        errors.add(attribute, :closed)
      end
    end

    # Copia los datos del formulario a los dos lados y comprueba el invariante.
    # Solo si los datos son válidos, para no repetir los mismos errores.
    def legs_are_valid
      return if errors.any?

      sync_legs
      if legs.size != 2 || outflow.nil? || inflow.nil?
        errors.add(:base, :two_legs)
      elsif outflow.date != inflow.date || outflow.household_id != inflow.household_id ||
          (outflow.currency == inflow.currency && outflow.amount_cents != -inflow.amount_cents)
        errors.add(:base, :unbalanced)
      end

      legs.each do |leg|
        next if leg.valid?

        leg.errors.each { |error| errors.add(:base, error.full_message) unless errors.added?(:base, error.full_message) }
      end
    end

    def sync_legs
      out_leg = outflow || legs.build
      in_leg = inflow || legs.build
      sent = amount_cents.to_i
      received = to_amount_cents.to_i

      { out_leg => [ from_account, -sent ], in_leg => [ to_account, received ] }.each do |leg, (account, signed_cents)|
        leg.assign_attributes(household_id: household_id, account_id: account.id, currency: account.currency,
                              amount_cents: signed_cents, date: date, notes: notes, category_id: nil, payee: nil)
        leg.status = @status if defined?(@status)
      end
      out_leg.recurring_payment_id = @recurring_payment_id if defined?(@recurring_payment_id)
    end

    def subunit_to_unit(code)
      (Money::Currency.find(code.to_s) || Money.default_currency).subunit_to_unit
    end
end
