# Pago recurrente (PRD-F2 §5, US-0201): un gasto, un ingreso o una
# transferencia que se repite cada N semanas, meses o años desde `starts_on`.
#
# El importe se guarda siempre en positivo: el signo lo pone `flow` al generar
# el movimiento (US-0203). La moneda es la de la cuenta; en las transferencias,
# las dos cuentas tienen la misma (ADR-0014 C, como Transfer).
#
# Las fechas se calculan desde `starts_on` con `advance` de ActiveSupport, nunca
# encadenando la anterior: un pago el 31/01 vence el 28/02 (29/02 en bisiesto)
# y vuelve al 31/03, sin quedarse en el 28.
class RecurringPayment < ApplicationRecord
  include ConstraintViolationErrors

  FLOWS = %w[ expense income transfer ].freeze
  KINDS = %w[ bill subscription ].freeze
  INTERVAL_UNITS = %w[ week month year ].freeze
  STATUSES = %w[ active paused cancelled ].freeze
  PRIORITIES = %w[ essential replaceable cancel_soon cancel_now trial ].freeze
  # Las frecuencias del formulario (las de Notion): [unidad, cada cuántas]
  FREQUENCIES = {
    "weekly" => [ "week", 1 ],
    "biweekly" => [ "week", 2 ],
    "monthly" => [ "month", 1 ],
    "quarterly" => [ "month", 3 ],
    "yearly" => [ "year", 1 ]
  }.freeze
  # Al generar, las ocurrencias más antiguas que esto se saltan: un alta con
  # inicio en el pasado no llena la lista de atrasados (decisión del 02/12)
  MAX_OVERDUE_DAYS = 31
  # El dashboard avisa del fin de un periodo de prueba con estos días (US-0208)
  TRIAL_WARNING_DAYS = 3

  belongs_to :household
  belongs_to :account
  belongs_to :to_account, class_name: "Account", optional: true
  belongs_to :category, optional: true
  # Los movimientos que generó: un pago con movimientos no se borra (US-0207)
  has_many :transactions, dependent: :restrict_with_error
  # Ocurrencias saltadas (US-0205); la FK las borra con el pago
  has_many :skips, class_name: "RecurringPaymentSkip"

  enum :flow, FLOWS.index_with(&:itself), validate: true
  enum :kind, KINDS.index_with(&:itself), validate: { allow_nil: true }
  enum :interval_unit, INTERVAL_UNITS.index_with(&:itself), prefix: :every, validate: true
  enum :status, STATUSES.index_with(&:itself), default: :active, validate: true
  enum :priority, PRIORITIES.index_with(&:itself), prefix: true, validate: { allow_nil: true }

  monetize :amount_cents, with_model_currency: :currency

  constraint_error "recurring_payments_importe_positivo", :amount, :must_be_positive
  constraint_error "recurring_payments_intervalo_positivo", :interval_count, :greater_than
  constraint_error "recurring_payments_fin_tras_inicio", :ends_on, :before_start
  constraint_error "recurring_payments_transferencia_con_destino", :to_account_id, :blank
  constraint_error "recurring_payments_transferencia_sin_categoria", :category_id, :present
  constraint_error "recurring_payments_destino_distinto", :to_account_id, :same_as_from
  constraint_error "recurring_payments_kind_solo_en_gastos", :kind, :present
  constraint_error "recurring_payments_account_household_fk", :account_id, :invalid
  constraint_error "recurring_payments_account_currency_fk", :currency, :mismatch
  constraint_error "recurring_payments_to_account_household_fk", :to_account_id, :invalid
  constraint_error "recurring_payments_to_account_currency_fk", :to_account_id, :currency_mismatch
  constraint_error "recurring_payments_category_household_fk", :category_id, :invalid

  normalizes :name, with: ->(name) { name.squish }
  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :name, presence: true, length: { maximum: 100 }
  validates :interval_count, numericality: { only_integer: true, greater_than: 0 }
  validates :starts_on, presence: true
  validate :amount_is_valid
  validate :ends_after_start
  validate :account_is_valid
  validate :transfer_is_valid
  validate :category_is_valid
  validates :trial_ends_on, presence: true, if: :priority_trial?

  before_validation :drop_fields_of_other_flows
  before_validation :copy_currency_from_account
  before_validation :apply_amount_input
  before_validation :recalculate_next_due_on
  after_save :forget_inputs

  scope :by_next_due, -> { order(:next_due_on, :name, :id) }
  # Pruebas que acaban entre hoy y dentro de TRIAL_WARNING_DAYS (US-0208)
  scope :trials_ending, ->(today = Date.current) {
    active.priority_trial.where(trial_ends_on: today..(today + TRIAL_WARNING_DAYS)).order(:trial_ends_on, :name)
  }

  # --- Fechas ---

  # La n-ésima fecha del calendario (0 = starts_on), sin tener en cuenta ends_on
  def occurrence(index)
    starts_on.advance(interval_unit.pluralize.to_sym => interval_count * index)
  end

  # La primera fecha estrictamente posterior a `date`, o nil si ya pasó ends_on
  def occurrence_after(date)
    each_occurrence { |day| return day if day > date }
    nil
  end

  # Las fechas entre `from` y `to`, ambas incluidas, sin pasar de ends_on
  def occurrences_between(from, to)
    days = []
    each_occurrence do |day|
      break if day > to

      days << day if day >= from
    end
    days
  end

  # La fecha del calendario anterior a `date` (nil si `date` es la primera)
  def occurrence_before(date)
    previous = nil
    each_occurrence do |day|
      break if day >= date

      previous = day
    end
    previous
  end

  # Coste o cobro en sentido: el gasto en negativo, el ingreso en positivo y la
  # transferencia en positivo (sale de una cuenta y entra en otra)
  def signed_amount_cents
    expense? ? -amount_cents : amount_cents
  end

  # Coste mensual normalizado en céntimos, sin redondear (US-0206): semanal ×
  # 52 / 12, quincenal × 26 / 12, trimestral / 3, anual / 12. Se redondea al
  # céntimo al final, al sumar, no por partida.
  def monthly_amount
    case interval_unit
    when "week" then Rational(amount_cents * 52, 12 * interval_count)
    when "month" then Rational(amount_cents, interval_count)
    when "year" then Rational(amount_cents, 12 * interval_count)
    end
  end

  # --- Generación (US-0203) ---

  # Crea como programados los movimientos desde next_due_on hasta `through`
  # (hoy + la antelación del hogar), también los atrasados, y avanza
  # next_due_on. Cada ocurrencia va en su transacción; si el índice único
  # (pago, fecha) la rechaza es que ya estaba generada (dos jobs a la vez).
  # Si un movimiento no es válido (cuenta cerrada, categoría archivada) se
  # informa y se para: next_due_on se queda en esa fecha y se reintenta mañana.
  def generate_scheduled!(through: Date.current + household.recurring_lead_days)
    return unless active?

    skipped, days = occurrences_between(next_due_on, through)
      .partition { |day| day < Date.current - MAX_OVERDUE_DAYS }
    update_column(:next_due_on, calendar.occurrence_after(skipped.last)) if skipped.any?

    days.each do |day|
      transaction(requires_new: true) do
        begin
          create_scheduled!(day) unless skipped?(day) || in_trial?(day)
        rescue ActiveRecord::RecordNotUnique
          # Ya generada
        end
        update_column(:next_due_on, calendar.occurrence_after(day))
      end
    end
  rescue ActiveRecord::RecordInvalid => error
    Rails.error.report(error, handled: true, context: { recurring_payment_id: id })
  end

  # --- Periodo de prueba (US-0208) ---

  # Mientras dura la prueba no se genera nada: la primera ocurrencia que se
  # paga es la siguiente a trial_ends_on
  def in_trial?(day)
    priority_trial? && trial_ends_on.present? && day <= trial_ends_on
  end

  # Al pasar el fin de la prueba, la prioridad deja de ser "Periodo de prueba"
  # (en el job diario, después de generar)
  def self.end_trials!(today = Date.current)
    priority_trial.where(trial_ends_on: ...today).update_all(priority: nil, updated_at: Time.current)
  end

  # --- Saltar una ocurrencia (US-0205) ---

  def skipped?(day)
    skipped_dates.include?(day)
  end

  # Se puede saltar una ocurrencia con su movimiento aún programado, o una que
  # todavía no se ha generado (desde next_due_on, en un pago activo). Nunca una
  # ya registrada.
  def skippable?(day)
    movement = Transaction.find_by(recurring_payment_id: id, date: day)
    return movement.scheduled? if movement

    active? && day >= next_due_on && !skipped?(day) && !in_trial?(day) && occurrences_between(day, day).any?
  end

  # Salta la ocurrencia de `day`: borra su programado si existe (la
  # transferencia entera), la apunta para que el job no la genere y, si era
  # la próxima, avanza next_due_on a la siguiente sin saltar.
  def skip!(day)
    day = day.to_date
    transaction do
      lock!
      raise ArgumentError, "No se puede saltar el #{day}" unless skippable?(day)

      destroy_scheduled!(Transaction.where(recurring_payment_id: id, date: day).to_a)
      RecurringPaymentSkip.find_or_create_by!(recurring_payment_id: id, date: day)
      @skipped_dates = nil
      advance_past_skipped! if day == next_due_on
    end
  end

  # --- Pausar, reanudar y cancelar (US-0207) ---

  # Los movimientos programados que generó y siguen sin registrar
  def pending_scheduled
    Transaction.scheduled.where(recurring_payment_id: id)
  end

  # Pausa o cancela: el job deja de generar. Los programados pendientes se
  # borran si se pide (en las transferencias, la transferencia entera); los
  # conciliados no se tocan nunca.
  def stop!(new_status, drop_scheduled:)
    raise ArgumentError, "Estado no válido: #{new_status}" unless new_status.to_s.in?(%w[ paused cancelled ])

    transaction do
      destroy_pending_scheduled! if drop_scheduled
      update!(status: new_status)
    end
  end

  # Vuelve a activo con el próximo vencimiento en o después de hoy: lo que
  # cayó mientras estaba pausado no se genera
  def resume!(today: Date.current)
    update!(status: "active", next_due_on: calendar.occurrence_after(today - 1))
    generate_scheduled!
  end

  # --- Generar y registrar (US-0202) ---

  # La ocurrencia de next_due_on aún no tiene movimiento y se puede registrar
  # (activo y sin pasar de ends_on). Solo esa: las siguientes, cuando llegue su
  # turno, para que el job no las vuelva a generar con otra fecha.
  def next_occurrence_pending?
    active? && next_due_on.present? && !in_trial?(next_due_on) && occurrences_between(next_due_on, next_due_on).any?
  end

  # Genera la ocurrencia de next_due_on, como el job, y la registra con el
  # importe y la fecha reales en un solo paso. Devuelve el movimiento (el lado
  # de salida en una transferencia): conciliado y sin errores, o con los errores
  # y todo deshecho. Si el job ya la generó, ActiveRecord::RecordNotUnique.
  def record_next_payment(amount_input:, date:)
    payment = nil
    transaction do
      lock!
      raise ActiveRecord::RecordNotFound unless next_occurrence_pending?

      day = next_due_on
      generated = create_scheduled!(day)
      payment = generated.is_a?(Transfer) ? generated.outflow : generated
      update_column(:next_due_on, calendar.occurrence_after(day))
      payment.record_payment(amount_input: amount_input, date: date) || raise(ActiveRecord::Rollback)
    end
    # Deshecho: next_due_on vuelve a la ocurrencia que no se registró
    reload if payment.errors.any?
    payment
  end

  # --- Formulario ---

  # Frecuencia del formulario ("monthly"…), o nil si no es una de las de la lista
  def frequency
    FREQUENCIES.key([ interval_unit, interval_count ])
  end

  # Una frecuencia desconocida deja la unidad vacía: no pasa la validación
  def frequency=(value)
    self.interval_unit, self.interval_count = FREQUENCIES.fetch(value.to_s) { [ nil, interval_count ] }
  end

  # Importe del formulario, siempre en positivo; admite coma decimal ("13,99", "1.234,56")
  def amount_input
    return @amount_input if defined?(@amount_input)
    return if amount_cents.nil?

    format("%.#{subunit_digits}f", amount_cents.to_d / subunit_to_unit).tr(".", ",")
  end

  def amount_input=(value)
    @amount_input = value.to_s.strip
  end

  private
    # Recorre el calendario hasta ends_on (o sin fin: el bloque debe cortar)
    def each_occurrence
      return if starts_on.nil? || interval_unit.nil? || interval_count.to_i <= 0

      index = 0
      loop do
        day = occurrence(index)
        break if ends_on && day > ends_on

        yield day
        index += 1
      end
    end

    # El calendario sin ends_on: tras la última ocurrencia, next_due_on pasa de
    # ends_on y occurrences_between ya no devuelve nada
    def calendar
      self.class.new(starts_on: starts_on, interval_unit: interval_unit, interval_count: interval_count)
    end

    def destroy_pending_scheduled!
      destroy_scheduled!(pending_scheduled.to_a)
    end

    # En una transferencia se borra la transferencia entera (los dos lados)
    def destroy_scheduled!(movements)
      Transfer.includes(:legs).where(id: movements.filter_map(&:transfer_id)).find_each(&:destroy!)
      movements.reject(&:transfer_id).each(&:destroy!)
    end

    # Con las saltadas precargadas (vencimientos) no hace consulta
    def skipped_dates
      @skipped_dates ||= if association(:skips).loaded?
        skips.map(&:date).to_set
      else
        RecurringPaymentSkip.where(recurring_payment_id: id).pluck(:date).to_set
      end
    end

    def advance_past_skipped!
      day = next_due_on
      day = calendar.occurrence_after(day) while skipped?(day)
      update_column(:next_due_on, day)
    end

    def create_scheduled!(day)
      if transfer?
        Transfer.record!(household: household, from: account_record, to: to_account_record, amount_cents: amount_cents,
                         date: day, notes: notes, status: :scheduled, recurring_payment_id: id)
      else
        Transaction.create!(household_id: household_id, account_id: account_id, category_id: category_id,
                            amount_cents: signed_amount_cents, date: day, status: :scheduled, payee: name,
                            notes: notes, recurring_payment_id: id)
      end
    end

    # Sin pasar por las asociaciones: con strict_loading no se cargan perezosamente
    def account_record
      find_record(:account, Account, account_id)
    end

    def to_account_record
      find_record(:to_account, Account, to_account_id)
    end

    def category_record
      find_record(:category, Category, category_id)
    end

    def find_record(name, model, id)
      return if id.nil?
      return public_send(name) if association(name).loaded? && public_send(name)&.id == id

      @records ||= {}
      @records[[ model, id ]] ||= model.find_by(id: id)
    end

    # Lo que el tipo no admite se descarta: el formulario solo oculta los campos
    def drop_fields_of_other_flows
      self.to_account_id = nil unless transfer?
      self.category_id = nil if transfer?
      self.kind = nil unless expense?
      self.trial_ends_on = nil unless priority_trial?
    end

    def copy_currency_from_account
      self.currency = account_record.currency if account_record
    end

    def apply_amount_input
      return unless defined?(@amount_input)
      return unless (amount = Transaction.parse_amount_input(@amount_input))

      self.amount_cents = (amount.abs * subunit_to_unit).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    # Al crear vence en starts_on. Al cambiar la frecuencia o el inicio se
    # recalcula a partir de la última fecha ya generada o pagada (la anterior
    # al vencimiento actual en el calendario de antes); los movimientos ya
    # generados no cambian.
    def recalculate_next_due_on
      return if starts_on.nil? || interval_unit.nil? || interval_count.to_i <= 0
      return self.next_due_on = starts_on if new_record?
      return unless starts_on_changed? || interval_unit_changed? || interval_count_changed?

      last_handled = previous_schedule.occurrence_before(next_due_on_was)
      self.next_due_on = last_handled ? (occurrence_after(last_handled) || next_due_on) : starts_on
    end

    def previous_schedule
      self.class.new(starts_on: starts_on_was, interval_unit: interval_unit_was,
                     interval_count: interval_count_was)
    end

    def forget_inputs
      remove_instance_variable(:@amount_input) if defined?(@amount_input)
    end

    def amount_is_valid
      if defined?(@amount_input) && Transaction.parse_amount_input(@amount_input).nil?
        errors.add(:amount, @amount_input.blank? ? :blank : :not_a_number)
      elsif !amount_cents.to_i.positive?
        errors.add(:amount, :must_be_positive)
      end
    end

    def ends_after_start
      errors.add(:ends_on, :before_start) if ends_on && starts_on && ends_on < starts_on
    end

    def account_is_valid
      candidate = account_record
      if candidate.nil? || candidate.household_id != household_id
        errors.add(:account_id, account_id.nil? ? :blank : :invalid)
      elsif candidate.closed? && (new_record? || account_id_changed?)
        errors.add(:account_id, :closed)
      end
    end

    # Mismas reglas que los CHECK de transferencia, más la misma moneda
    def transfer_is_valid
      return unless transfer?

      candidate = to_account_record
      if candidate.nil?
        errors.add(:to_account_id, to_account_id.nil? ? :blank : :invalid)
      elsif candidate.household_id != household_id
        errors.add(:to_account_id, :invalid)
      elsif to_account_id == account_id
        errors.add(:to_account_id, :same_as_from)
      elsif candidate.closed? && (new_record? || to_account_id_changed?)
        errors.add(:to_account_id, :closed)
      elsif account_record && candidate.currency != account_record.currency
        errors.add(:to_account_id, :currency_mismatch)
      end
    end

    # Categoría del hogar y del mismo tipo que el pago (como el formulario de movimientos)
    def category_is_valid
      return unless category_id?

      candidate = category_record
      if candidate.nil? || candidate.household_id != household_id
        errors.add(:category_id, :invalid)
      elsif !transfer? && candidate.kind != flow
        errors.add(:category_id, :kind_mismatch)
      elsif candidate.archived? && (new_record? || category_id_changed?)
        errors.add(:category_id, :archived)
      end
    end

    def money_currency
      Money::Currency.find(currency.to_s) || Money.default_currency
    end

    def subunit_to_unit
      money_currency.subunit_to_unit
    end

    def subunit_digits
      Math.log10(subunit_to_unit).round
    end
end
