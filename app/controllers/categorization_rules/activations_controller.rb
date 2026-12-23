module CategorizationRules
  # Encender y apagar una regla desde la lista
  class ActivationsController < ApplicationController
    before_action :set_rule

    def create
      if @rule.update(enabled: true)
        redirect_to categorization_rules_path, success: t(".success"), status: :see_other
      else
        redirect_to categorization_rules_path, error: @rule.errors.full_messages.to_sentence, status: :see_other
      end
    end

    # Apagar siempre se puede, aunque su categoría esté archivada
    def destroy
      @rule.update!(enabled: false)
      redirect_to categorization_rules_path, success: t(".success"), status: :see_other
    end

    private
      def set_rule
        @rule = Current.household.categorization_rules.find(params[:categorization_rule_id])
      end
  end
end
