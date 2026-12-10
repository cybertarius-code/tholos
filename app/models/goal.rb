# Meta financiera (PRD-F4 §5, US-0401): ahorrar hasta un objetivo o amortizar
# una deuda. Una hucha es una meta de tipo sinking_fund que avanza con
# aportaciones: no hay modelo aparte.
#
# La dirección sale del tipo: debt_payoff amortiza (pay_down) y el resto
# acumula (build_up). Los importes se guardan en positivo; en pay_down,
# starting_cents es la deuda al empezar.
class Goal < ApplicationRecord
  include ConstraintViolationErrors

  KINDS = %w[ savings debt_payoff sinking_fund other ].freeze
  DIRECTIONS = %w[ build_up pay_down ].freeze
  PROGRESS_SOURCES = %w[ account contributions ].freeze
  PRIORITIES = %w[ high medium low ].freeze
  STATUSES = %w[ active paused completed archived ].freeze

  belongs_to :household
  belongs_to :account, optional: true
  # Con aportaciones no se borra: se archiva (US-0401)
  has_many :contributions, dependent: :restrict_with_error
  # El plan de acción (US-0404) y los hitos (US-0405) van con la meta
  has_many :tasks, class_name: "GoalTask", dependent: :delete_all
  has_many :milestones, dependent: :delete_all
  # El deseo del que salió (US-0409) queda sin enlazar (también lo hace la FK)
  has_many :wishlist_items, dependent: :nullify

  enum :kind, KINDS.index_with(&:itself), validate: true
  enum :direction, DIRECTIONS.index_with(&:itself), validate: true
  enum :progress_source, PROGRESS_SOURCES.index_with(&:itself), prefix: :from, default: :contributions, validate: true
  enum :priority, PRIORITIES.index_with(&:itself), prefix: true, validate: { allow_nil: true }
  enum :status, STATUSES.index_with(&:itself), default: :active, validate: true

  # Sin las validaciones de money-rails: amounts_are_valid ya las cubre con mejores mensajes
  monetize :target_cents, :starting_cents, with_model_currency: :currency, disable_validation: true

  constraint_error "goals_objetivo_positivo", :target, :must_be_positive
  constraint_error "goals_inicial_no_negativo", :starting, :negative
  constraint_error "goals_fuente_cuenta_con_cuenta", :account_id, :blank
  constraint_error "goals_cuenta_solo_con_fuente_cuenta", :account_id, :present
  constraint_error "goals_direccion_del_tipo", :direction, :kind_mismatch
  constraint_error "goals_hucha_con_aportaciones", :progress_source, :sinking_fund
  constraint_error "goals_fin_tras_inicio", :target_on, :before_start
  constraint_error "goals_account_household_fk", :account_id, :invalid
  constraint_error "goals_account_currency_fk", :currency, :mismatch

  normalizes :name, with: ->(name) { name.squish }
  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :name, presence: true, length: { maximum: 100 }
  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validate :amounts_are_valid
  validate :direction_matches_kind
  validate :target_after_start
  validate :account_is_valid

  before_validation :derive_direction
  before_validation :drop_account_without_source
  before_validation :set_currency
  before_validation :apply_amount_inputs
  before_validation :propose_from_debt
  after_save :forget_inputs

  # La galería: las que están en marcha primero, por prioridad y nombre
  scope :ordered, -> {
    order(Arel.sql("CASE status WHEN 'active' THEN 0 WHEN 'paused' THEN 1 WHEN 'completed' THEN 2 ELSE 3 END"),
          Arel.sql("CASE priority WHEN 'high' THEN 0 WHEN 'medium' THEN 1 WHEN 'low' THEN 2 ELSE 3 END"),
          :name, :id)
  }
  scope :visible, -> { where.not(status: "archived") }
  # Huchas (US-0407): sinking_fund, que siempre avanza con aportaciones (CHECK)
  scope :sinking_funds, -> { where(kind: "sinking_fund", progress_source: "contributions") }
  scope :excluding_sinking_funds, -> { where.not(kind: "sinking_fund") }
  # Con la suma de sus aportaciones en la misma consulta (contributed_cents)
  scope :with_contributed, -> {
    select("goals.*", "(SELECT COALESCE(SUM(contributions.amount_cents), 0) FROM contributions " \
                      "WHERE contributions.goal_id = goals.id) AS contributed_cents")
  }

  # --- Avance (PRD-F4 §5) ---

  # Lo conseguido hasta hoy, en céntimos y en positivo cuando avanza. Los
  # pasivos tienen saldo negativo: la deuda actual es −saldo.
  #
  #   build_up + cuenta         saldo actual de la cuenta
  #   pay_down + cuenta         deuda al empezar − deuda actual
  #   build_up + aportaciones   importe inicial + Σ aportaciones
  #   pay_down + aportaciones   Σ aportaciones (lo amortizado)
  def current_cents
    if from_account?
      build_up? ? account_balance_cents : starting_cents + account_balance_cents
    else
      build_up? ? starting_cents + contributed_cents : contributed_cents
    end
  end

  # Σ aportaciones (con las retiradas en negativo); sin consulta si viene de
  # with_contributed o de Goal.load_progress
  attr_writer :contributed_cents

  def contributed_cents
    return self[:contributed_cents].to_i if has_attribute?(:contributed_cents)

    @contributed_cents ||= Contribution.where(goal_id: id).sum(:amount_cents)
  end

  # Saldo actual de la cuenta vinculada; en lote, con Goal.load_progress
  attr_writer :account_balance_cents

  def account_balance_cents
    @account_balance_cents ||= Account.balances_for([ account_record ]).fetch(account_id).first
  end

  # Prepara el avance de varias metas sin N+1: la cuenta (reutilizando las ya
  # cargadas) y los saldos de todas en una consulta. `balances` admite los ya
  # calculados ({ account_id => [actual, proyectado] }, Account.balances_for).
  def self.load_progress(goals, accounts: nil, balances: {})
    load_contributed(goals)
    linked = goals.select(&:from_account?)
    return goals if linked.empty?

    ActiveRecord::Associations::Preloader.new(records: linked, associations: :account, available_records: accounts.to_a).call
    missing = linked.map(&:account).uniq.reject { |account| balances.key?(account.id) }
    balances = balances.merge(Account.balances_for(missing)) if missing.any?
    linked.each { |goal| goal.account_balance_cents = balances.fetch(goal.account_id).first }
    goals
  end

  # Σ aportaciones de las que no vienen de with_contributed, en una consulta
  def self.load_contributed(goals)
    pending = goals.select { |goal| goal.from_contributions? && !goal.has_attribute?(:contributed_cents) }
    return if pending.empty?

    sums = Contribution.where(goal_id: pending.map(&:id)).group(:goal_id).sum(:amount_cents)
    pending.each { |goal| goal.contributed_cents = sums.fetch(goal.id, 0) }
  end

  # Las metas del hogar con su avance listo: aportaciones en la misma consulta
  # y saldos de las cuentas en otra (Goal.load_progress)
  def self.with_progress(scope, accounts: nil, balances: {})
    complete_reached!(load_progress(scope.with_contributed.to_a, accounts: accounts, balances: balances))
  end

  # Cuentas que puede seguir una meta: abiertas, de activo para acumular y
  # tarjetas o préstamos para amortizar
  def self.eligible_account?(account, direction)
    account.open? && account.liability? == (direction.to_s == "pay_down")
  end

  # Avance / objetivo, como Rational (1 = 100 %); puede pasar de 1
  def progress
    return 0 unless target_cents.to_i.positive?

    Rational(current_cents, target_cents)
  end

  def remaining_cents
    [ target_cents - current_cents, 0 ].max
  end

  # --- Progreso (US-0403) ---

  # Días de un mes para el ritmo necesario (PRD-F4 §5)
  DAYS_PER_MONTH = BigDecimal("30.44")

  def reached?
    progress >= 1
  end

  # Días hasta la fecha objetivo (negativos si ya pasó); nil sin fecha
  def days_left(today = Date.current)
    (target_on - today).to_i if target_on
  end

  # Lo que hay que apartar (o amortizar) al mes para llegar a tiempo: restante
  # / meses hasta target_on. nil sin fecha, completada o con la fecha pasada.
  def required_monthly_cents(today = Date.current)
    days = days_left(today)
    return if days.nil? || !days.positive? || completed? || reached?

    (remaining_cents * DAYS_PER_MONTH / days).ceil
  end

  # Retrasada: por debajo del progreso esperado en línea recta entre starts_on
  # y target_on (PRD-F4 §10). Solo con las dos fechas; se calcula, no se guarda.
  def behind?(today = Date.current)
    return false unless starts_on && target_on && today >= starts_on

    span = (target_on - starts_on).to_i
    expected = span.zero? || today >= target_on ? 1 : Rational((today - starts_on).to_i, span)
    progress < expected
  end

  # Estado que se enseña: archivada, pausada, completada (guardada o al 100 %),
  # retrasada o en curso
  def state(today = Date.current)
    return status if archived? || paused?
    return "completed" if completed? || reached?

    behind?(today) ? "behind" : "on_track"
  end

  # Las activas que han llegado al 100 % pasan a completadas (una consulta, solo
  # si hay alguna). No se deshace solo: una hucha se gasta después de llenarse.
  def self.complete_reached!(goals)
    reached = goals.select { |goal| goal.active? && goal.reached? }
    return goals if reached.empty?

    where(id: reached.map(&:id), status: "active").update_all(status: "completed", updated_at: Time.current)
    reached.each do |goal|
      goal.status = "completed"
      goal.clear_attribute_changes([ :status ])
    end
    goals
  end

  # --- Formulario ---

  # Importes del formulario, en positivo y con coma decimal ("10.000", "1.234,56")
  def target_input
    input_for(:target)
  end

  def target_input=(value)
    @inputs ||= {}
    @inputs[:target] = value.to_s.strip
  end

  def starting_input
    input_for(:starting)
  end

  def starting_input=(value)
    @inputs ||= {}
    @inputs[:starting] = value.to_s.strip
  end

  private
    def input_for(name)
      return @inputs[name] if @inputs&.key?(name)

      cents = public_send(:"#{name}_cents")
      return if cents.nil? || (new_record? && cents.zero?)

      format("%.#{subunit_digits}f", cents.to_d / subunit_to_unit).tr(".", ",")
    end

    def parsed_input(name)
      value = @inputs&.[](name)
      return :absent if value.nil?
      return :blank if value.blank?

      Transaction.parse_amount_input(value) || :invalid
    end

    def apply_amount_inputs
      { target: :target_cents, starting: :starting_cents }.each do |name, column|
        amount = parsed_input(name)
        if amount.is_a?(BigDecimal)
          self[column] = (amount * subunit_to_unit).round(0, BigDecimal::ROUND_HALF_UP).to_i
        elsif amount == :blank && name == :starting
          self[column] = 0
        end
      end
    end

    def forget_inputs
      @inputs = nil
    end

    def amounts_are_valid
      case parsed_input(:target)
      when :blank then errors.add(:target, :blank)
      when :invalid then errors.add(:target, :not_a_number)
      else errors.add(:target, :must_be_positive) unless target_cents.to_i.positive?
      end

      if parsed_input(:starting) == :invalid
        errors.add(:starting, :not_a_number)
      elsif starting_cents.to_i.negative?
        errors.add(:starting, :negative)
      end
    end

    def derive_direction
      self.direction = debt_payoff? ? "pay_down" : "build_up" if kind.in?(KINDS)
    end

    def drop_account_without_source
      self.account_id = nil unless from_account?
    end

    # La de la cuenta vinculada o, sin cuenta, la base del hogar
    def set_currency
      if account_record
        self.currency = account_record.currency
      elsif household && (currency.blank? || account_id_changed?)
        self.currency = household.base_currency
      end
    end

    # Al vincular una cuenta para amortizar se propone la deuda actual como
    # importe inicial y, si no hay objetivo, liquidarla entera
    def propose_from_debt
      return unless pay_down? && from_account? && account_record && (new_record? || account_id_changed?)

      debt = [ -account_record_balance, 0 ].max
      self.starting_cents = debt if starting_cents.to_i.zero? && parsed_input(:starting) != :invalid
      return unless parsed_input(:target) == :blank || (parsed_input(:target) == :absent && target_cents.to_i.zero?)

      @inputs&.delete(:target)
      self.target_cents = starting_cents
    end

    def account_record_balance
      @account_balance_cents = nil
      account_balance_cents
    end

    # Sin pasar por la asociación: con strict_loading no se carga perezosamente
    def account_record
      return if account_id.nil?
      return account if association(:account).loaded? && account&.id == account_id

      @account_record = nil if @account_record&.id != account_id
      @account_record ||= Account.find_by(id: account_id)
    end

    def direction_matches_kind
      return unless kind.in?(KINDS) && direction.in?(DIRECTIONS)

      errors.add(:direction, :kind_mismatch) if debt_payoff? != pay_down?
    end

    def target_after_start
      errors.add(:target_on, :before_start) if starts_on && target_on && target_on < starts_on
    end

    # Cuenta del hogar, abierta al vincularla y del tipo que pide la dirección
    def account_is_valid
      errors.add(:progress_source, :sinking_fund) if sinking_fund? && from_account?
      return unless from_account?

      candidate = account_record
      if candidate.nil? || candidate.household_id != household_id
        errors.add(:account_id, account_id.nil? ? :blank : :invalid)
      elsif candidate.closed? && (new_record? || account_id_changed?)
        errors.add(:account_id, :closed)
      elsif direction.in?(DIRECTIONS) && candidate.liability? != pay_down?
        errors.add(:account_id, pay_down? ? :not_a_liability : :not_an_asset)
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
