# Presupuesto de un mes (PRD-F3 §5, US-0301): uno por hogar y mes, con el mes
# siempre en día 1 y en la moneda base del hogar (sin conversión hasta F6).
class Budget < ApplicationRecord
  include ConstraintViolationErrors

  belongs_to :household
  has_many :lines, class_name: "BudgetLine", dependent: :delete_all

  constraint_error "index_budgets_on_household_id_and_month", :month, :taken
  constraint_error "budgets_objetivo_no_negativo", :income_goal, :must_not_be_negative

  normalizes :month, with: ->(month) { month.beginning_of_month }
  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :month, presence: true
  validates :month, uniqueness: { scope: :household_id }, if: :month?

  before_validation :copy_currency_from_household, on: :create

  scope :chronological, -> { order(:month) }

  # "2026-11": el parámetro de /presupuesto/2026-11
  def self.parse_month(value)
    Date.strptime(value.to_s, "%Y-%m")
  rescue Date::Error
    nil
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
  # que ahora tiene hijas). También el objetivo de ingresos, si no hay uno.
  def copy_from_previous!
    source = previous
    return CopyResult.new(source: nil, copied: 0, skipped: []) unless source

    transaction do
      taken = BudgetLine.where(budget_id: id).pluck(:category_id).to_set
      copied = 0
      skipped = []
      BudgetLine.where(budget_id: source.id).includes(:category).find_each do |line|
        next if taken.include?(line.category_id)

        copy = BudgetLine.new(budget_id: id, category_id: line.category_id, amount_cents: line.amount_cents)
        copy.save ? copied += 1 : skipped << line.category.name
      end
      update!(income_goal_cents: source.income_goal_cents) if income_goal_cents.nil? && source.income_goal_cents
      CopyResult.new(source: source, copied: copied, skipped: skipped.sort)
    end
  end

  private
    def copy_currency_from_household
      self.currency ||= Household.where(id: household_id).pick(:base_currency)
    end
end
