# Reglas de categorización de los extractos (US-0604), en Ajustes
class CategorizationRulesController < ApplicationController
  before_action :set_rule, only: %i[ edit update destroy ]

  def index
    @rules = Current.household.categorization_rules.ordered.to_a
  end

  def new
    @rule = Current.household.categorization_rules.new
  end

  def create
    @rule = Current.household.categorization_rules.new(rule_params)

    if @rule.save
      redirect_to categorization_rules_path, success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @rule.update(rule_params)
      redirect_to categorization_rules_path, success: t(".success"), status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @rule.destroy!
    redirect_to categorization_rules_path, success: t(".success"), status: :see_other
  end

  private
    def set_rule
      @rule = Current.household.categorization_rules.find(params[:id])
    end

    def rule_params
      params.expect(categorization_rule: %i[ pattern match target payee account_id direction min_input max_input enabled ])
    end
end
