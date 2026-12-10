# Plan de acción de una meta (US-0404): alta, edición en línea (?editar= en
# la pestaña Plan, dentro del Turbo Frame de la tarea) y borrado
class Goals::TasksController < GoalsController
  skip_before_action :set_goal
  before_action :set_parent

  def create
    task = @parent.tasks.new(task_params)

    if task.save
      redirect_to goal_path(@parent, pestana: "plan"), success: t(".success")
    else
      render_plan(new_task: task)
    end
  end

  def update
    task = @parent.tasks.find(params[:id])

    if task.update(task_params)
      redirect_to goal_path(@parent, pestana: "plan"), success: t(".success")
    else
      render_plan(editing: task)
    end
  end

  def destroy
    @parent.tasks.find(params[:id]).destroy!
    redirect_to goal_path(@parent, pestana: "plan"), success: t(".success")
  end

  private
    def set_parent
      @parent = Current.household.goals.find(params[:goal_id])
    end

    def render_plan(**forms)
      load_goal_page(@parent.id, tab: "plan", **forms)
      render "goals/show", status: :unprocessable_content
    end

    def task_params
      params.expect(goal_task: %i[ name kind due_on status notes ])
    end
end
