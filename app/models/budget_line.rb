# Partida de un presupuesto (PRD-F3 §5, US-0301): una categoría de gasto,
# activa y sin hijas (ADR-0015), del hogar del presupuesto. Un padre con hijas
# no lleva partida: muestra la suma de las de sus hijas.
class BudgetLine < ApplicationRecord
  include ConstraintViolationErrors

  # Estado inteligente (PRD-F3 §5, US-0303): por debajo del 80 % en rango, del
  # 80 al 100 % cerca del límite, por encima excedido; sin gasto, sin usar
  STATES = %w[ on_track warning over unused ].freeze
  WARNING_PERCENT = 80

  belongs_to :budget
  belongs_to :category

  constraint_error "index_budget_lines_on_budget_id_and_category_id", :category_id, :taken
  constraint_error "budget_lines_importe_no_negativo", :amount, :must_not_be_negative

  validates :category_id, uniqueness: { scope: :budget_id }, if: :category_id?
  validate :amount_is_valid
  validate :category_is_eligible, if: -> { category_id? && (new_record? || category_id_changed?) }

  before_validation :apply_amount_input
  after_save :forget_amount_input

  # Importe del formulario: "200", "1.234,56" (como los movimientos)
  def amount_input
    return @amount_input if defined?(@amount_input)
    return if amount_cents.nil?

    format("%.2f", amount_cents.to_d / 100).tr(".", ",")
  end

  def amount_input=(value)
    @amount_input = value.to_s.strip
  end

  # % gastado sobre lo presupuestado, o nil si la partida es de 0 €
  def self.percent_for(budgeted_cents, actual_cents)
    return if budgeted_cents.zero?

    Rational(actual_cents * 100, budgeted_cents)
  end

  def self.state_for(budgeted_cents, actual_cents)
    return "unused" unless actual_cents.positive?

    percent = percent_for(budgeted_cents, actual_cents)
    if percent.nil? || percent > 100 then "over"
    elsif percent >= WARNING_PERCENT then "warning"
    else "on_track"
    end
  end

  # Categorías que admiten partida: de gasto, activas y sin hijas (ni archivadas)
  def self.eligible_categories(household)
    household.categories.expense.active.where.not(id: Category.where.not(parent_id: nil).select(:parent_id))
  end

  private
    def apply_amount_input
      return unless defined?(@amount_input)
      return unless (amount = Transaction.parse_amount_input(@amount_input))

      self.amount_cents = (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    def forget_amount_input
      remove_instance_variable(:@amount_input) if defined?(@amount_input)
    end

    def amount_is_valid
      if defined?(@amount_input) && Transaction.parse_amount_input(@amount_input).nil?
        errors.add(:amount, @amount_input.blank? ? :blank : :not_a_number)
      elsif amount_cents.nil?
        errors.add(:amount, :blank)
      elsif amount_cents.negative?
        errors.add(:amount, :must_not_be_negative)
      end
    end

    # Sin pasar por las asociaciones: con strict_loading no se cargan perezosamente
    def category_is_eligible
      candidate = Category.find_by(id: category_id)
      household_id = Budget.where(id: budget_id).pick(:household_id)
      if candidate.nil? || candidate.household_id != household_id
        errors.add(:category_id, :invalid)
      elsif !candidate.expense?
        errors.add(:category_id, :not_expense)
      elsif candidate.archived?
        errors.add(:category_id, :archived)
      elsif Category.exists?(parent_id: candidate.id)
        errors.add(:category_id, :has_children)
      end
    end
end
