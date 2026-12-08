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

  private
    def copy_currency_from_household
      self.currency ||= Household.where(id: household_id).pick(:base_currency)
    end
end
