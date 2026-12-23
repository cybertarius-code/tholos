module CategorizationRules
  class PositionsController < ApplicationController
    # Subir o bajar; la lista se refresca con morphing (como las categorías)
    def update
      rule = Current.household.categorization_rules.find(params[:categorization_rule_id])
      rule.move!(params.expect(:direction).presence_in(%w[ up down ]) || raise(ActionController::BadRequest))

      redirect_to categorization_rules_path, status: :see_other
    end
  end
end
