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

  enum :kind, KINDS.index_with(&:itself), validate: true
  enum :direction, DIRECTIONS.index_with(&:itself), validate: true
  enum :progress_source, PROGRESS_SOURCES.index_with(&:itself), prefix: :from, default: :contributions, validate: true
  enum :priority, PRIORITIES.index_with(&:itself), prefix: true, validate: { allow_nil: true }
  enum :status, STATUSES.index_with(&:itself), default: :active, validate: true

  monetize :target_cents, :starting_cents, with_model_currency: :currency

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
  before_validation :default_currency
  before_validation :apply_amount_inputs
  after_save :forget_inputs

  # La galería: las que están en marcha primero, por prioridad y nombre
  scope :ordered, -> {
    order(Arel.sql("CASE status WHEN 'active' THEN 0 WHEN 'paused' THEN 1 WHEN 'completed' THEN 2 ELSE 3 END"),
          Arel.sql("CASE priority WHEN 'high' THEN 0 WHEN 'medium' THEN 1 WHEN 'low' THEN 2 ELSE 3 END"),
          :name, :id)
  }
  scope :visible, -> { where.not(status: "archived") }

  # --- Avance (PRD-F4 §5) ---

  # Lo conseguido hasta hoy, en céntimos y en positivo cuando avanza
  def current_cents
    build_up? ? starting_cents : 0
  end

  # Avance / objetivo, como Rational (1 = 100 %); puede pasar de 1
  def progress
    return 0 unless target_cents.to_i.positive?

    Rational(current_cents, target_cents)
  end

  def remaining_cents
    [ target_cents - current_cents, 0 ].max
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
      return if cents.nil? || (name == :target && new_record? && cents.zero?)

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

    def default_currency
      self.currency = household.base_currency if currency.blank? && household
    end

    def direction_matches_kind
      return unless kind.in?(KINDS) && direction.in?(DIRECTIONS)

      errors.add(:direction, :kind_mismatch) if debt_payoff? != pay_down?
    end

    def target_after_start
      errors.add(:target_on, :before_start) if starts_on && target_on && target_on < starts_on
    end

    # La elección de cuenta se completa en US-0402; aquí, lo que exige la BD
    def account_is_valid
      errors.add(:progress_source, :sinking_fund) if sinking_fund? && from_account?
      return unless from_account?

      errors.add(:account_id, :blank) if account_id.nil?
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
