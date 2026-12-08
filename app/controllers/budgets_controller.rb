# Presupuesto mensual (US-0301): /presupuesto/2026-11. Sin presupuesto creado,
# la página ofrece crearlo.
class BudgetsController < ApplicationController
  before_action :set_month, only: %i[ show create update ]

  # /presupuesto: el mes en curso
  def index
    redirect_to budget_path(Date.current.strftime("%Y-%m"))
  end

  def show
    @budget = Current.household.budgets.find_by(month: @month)
    @overview = BudgetOverview.new(@budget) if @budget
    @previous = Current.household.budgets.where(month: ...@month).order(month: :desc).first
  end

  def create
    budget = Current.household.budgets.create_or_find_by!(month: @month)
    redirect_to budget_path(budget), success: t(".success", month: month_name(@month))
  end

  def update
    @budget = Current.household.budgets.find_by!(month: @month)
    if @budget.update(budget_params)
      redirect_to budget_path(@budget), success: t(".success")
    else
      @overview = BudgetOverview.new(@budget)
      @previous = @budget.previous
      render :show, status: :unprocessable_content
    end
  end

  private
    def set_month
      @month = Budget.parse_month(params[:month]) || raise(ActionController::RoutingError, "Mes no válido")
    end

    def budget_params
      params.expect(budget: %i[ income_goal_input notes ])
    end

    def month_name(month)
      l(month, format: :month_year)
    end
end
