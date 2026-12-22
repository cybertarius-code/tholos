# Presupuesto de un mes (PRD-F3 §5, US-0301): uno por hogar y mes, con el mes
# siempre en día 1 y en la moneda base del hogar; lo de otras se convierte al sumar (US-0612).
class Budget < ApplicationRecord
  include ConstraintViolationErrors

  belongs_to :household
  has_many :lines, class_name: "BudgetLine", dependent: :delete_all

  monetize :income_goal_cents, with_model_currency: :currency, allow_nil: true

  constraint_error "index_budgets_on_household_id_and_month", :month, :taken
  constraint_error "budgets_objetivo_no_negativo", :income_goal, :must_not_be_negative

  normalizes :month, with: ->(month) { month.beginning_of_month }
  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :month, presence: true
  validates :month, uniqueness: { scope: :household_id }, if: :month?
  validate :income_goal_is_valid

  before_validation :copy_currency_from_household, on: :create
  before_validation :apply_income_goal_input
  after_save :forget_income_goal_input

  scope :chronological, -> { order(:month) }

  # "2026-11": el parámetro de /presupuesto/2026-11
  def self.parse_month(value)
    Date.strptime(value.to_s, "%Y-%m")
  rescue Date::Error
    nil
  end

  # Objetivo de ingresos del formulario (US-0304): "3.000", "2500,50"; vacío lo quita
  def income_goal_input
    return @income_goal_input if defined?(@income_goal_input)
    return if income_goal_cents.nil?

    format("%.2f", income_goal_cents.to_d / 100).tr(".", ",")
  end

  def income_goal_input=(value)
    @income_goal_input = value.to_s.strip
  end

  def to_param
    month&.strftime("%Y-%m")
  end

  def month_range
    month..month.end_of_month
  end

  # El presupuesto más reciente anterior a este mes (US-0302)
  def previous
    Budget.where(household_id: household_id).where(month: ...month).order(month: :desc).first
  end

  # Resultado de copiar: de qué mes, cuántas partidas y cuáles se omitieron
  CopyResult = Data.define(:source, :copied, :skipped)

  # Copia las partidas del presupuesto anterior más reciente, con los mismos
  # importes (sin arrastrar el sobrante, PRD-F3 §10). No toca las partidas que
  # este mes ya tiene y omite las que ya no son válidas (categoría archivada o
  # que ahora tiene hijas, cuenta cerrada). También las partidas por cuenta
  # destino (US-0310) y el objetivo de ingresos, si no hay uno.
  def copy_from_previous!
    source = previous
    return CopyResult.new(source: nil, copied: 0, skipped: []) unless source

    transaction do
      taken = BudgetLine.where(budget_id: id).pluck(:category_id, :account_id).to_set
      copied = 0
      skipped = []
      BudgetLine.where(budget_id: source.id).includes(:category, :account).find_each do |line|
        next if taken.include?([ line.category_id, line.account_id ])

        copy = BudgetLine.new(budget_id: id, category_id: line.category_id, account_id: line.account_id,
                              amount_cents: line.amount_cents)
        copy.save ? copied += 1 : skipped << line.name
      end
      update!(income_goal_cents: source.income_goal_cents) if income_goal_cents.nil? && source.income_goal_cents
      CopyResult.new(source: source, copied: copied, skipped: skipped.sort)
    end
  end

  private
    def apply_income_goal_input
      return unless defined?(@income_goal_input)
      return self.income_goal_cents = nil if @income_goal_input.blank?
      return unless (amount = Transaction.parse_amount_input(@income_goal_input))

      self.income_goal_cents = (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    def forget_income_goal_input
      remove_instance_variable(:@income_goal_input) if defined?(@income_goal_input)
    end

    def income_goal_is_valid
      if defined?(@income_goal_input) && @income_goal_input.present? && Transaction.parse_amount_input(@income_goal_input).nil?
        errors.add(:income_goal, :not_a_number)
      elsif income_goal_cents&.negative?
        errors.add(:income_goal, :must_not_be_negative)
      end
    end

    def copy_currency_from_household
      self.currency ||= Household.where(id: household_id).pick(:base_currency)
    end
end
