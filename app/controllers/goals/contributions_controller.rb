# Aportaciones de una meta (US-0406): alta manual o enlazada a un movimiento, y borrado
class Goals::ContributionsController < GoalsController
  skip_before_action :set_goal

  def create
    goal = Current.household.goals.find(params[:goal_id])
    contribution = Contribution.new(contribution_params.merge(goal: goal))

    if contribution.save
      redirect_to goal_path(goal, pestana: "aportaciones"), success: t(".success")
    else
      load_goal_page(goal.id, tab: "aportaciones", contribution: contribution)
      render "goals/show", status: :unprocessable_content
    end
  end

  def destroy
    goal = Current.household.goals.find(params[:goal_id])
    Contribution.where(goal_id: goal.id).find(params[:id]).destroy!
    redirect_to goal_path(goal, pestana: "aportaciones"), success: t(".success")
  end

  private
    def contribution_params
      params.expect(contribution: %i[ amount_input date transaction_id notes ])
    end
end
