module CategorizationRules
  # "Probar" (US-0604): qué movimientos recientes encajan, sin cambiar nada
  class TrialsController < ApplicationController
    LIMIT = 50

    def show
      @rule = Current.household.categorization_rules.find(params[:categorization_rule_id])
      @matches = @rule.trial
    end
  end
end
