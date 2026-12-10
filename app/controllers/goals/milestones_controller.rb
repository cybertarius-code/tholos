# Hitos de una meta (US-0405): alta, edición en línea (?editar= en
# la pestaña Hitos, dentro del Turbo Frame del hito) y borrado
class Goals::MilestonesController < GoalsController
  skip_before_action :set_goal
  before_action :set_parent

  def create
    milestone = @parent.milestones.new(milestone_params)

    if milestone.save
      redirect_to goal_path(@parent, pestana: "hitos"), success: t(".success")
    else
      render_tab(new_step: milestone)
    end
  end

  def update
    milestone = @parent.milestones.find(params[:id])

    if milestone.update(milestone_params)
      redirect_to goal_path(@parent, pestana: "hitos"), success: t(".success")
    else
      render_tab(editing: milestone)
    end
  end

  def destroy
    @parent.milestones.find(params[:id]).destroy!
    redirect_to goal_path(@parent, pestana: "hitos"), success: t(".success")
  end

  private
    def set_parent
      @parent = Current.household.goals.find(params[:goal_id])
    end

    def render_tab(**forms)
      load_goal_page(@parent.id, tab: "hitos", **forms)
      render "goals/show", status: :unprocessable_content
    end

    def milestone_params
      params.expect(milestone: %i[ name due_on status ])
    end
end
