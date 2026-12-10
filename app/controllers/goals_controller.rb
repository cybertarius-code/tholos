# Metas y huchas (US-0401): galería, detalle con el progreso (US-0403), alta,
# edición, archivo y borrado
class GoalsController < ApplicationController
  TABS = %w[ aportaciones plan hitos ].freeze
  TYPES = %w[ metas huchas ].freeze

  before_action :set_goal, only: %i[ edit update destroy ]

  # Pestañas Metas / Huchas (?tipo=huchas, US-0407): las huchas son una vista
  # filtrada, activas y completas aparte. Las archivadas, juntas (?archivadas=1).
  def index
    @archived = params[:archivadas].present?
    @type = @archived ? nil : params[:tipo].presence_in(TYPES) || TYPES.first
    scope = Current.household.goals
    @archived_count = scope.archived.count unless @archived
    @goals = Goal.with_progress(index_scope(scope).ordered)
  end

  # Pestañas Aportaciones / Plan / Hitos (?pestana=)
  def show
    load_goal_page(params[:id])
  end

  def new
    @goal = Current.household.goals.new(kind: params[:kind].presence_in(Goal::KINDS) || "savings", starts_on: Date.current)
  end

  def create
    @goal = Current.household.goals.new(goal_params)

    if @goal.save
      redirect_to goals_path(tipo: ("huchas" if @goal.sinking_fund?)), success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @goal.update(goal_params)
      redirect_to goal_path(@goal), success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @goal.destroy
      redirect_to goals_path(tipo: ("huchas" if @goal.sinking_fund?)), success: t(".success")
    else
      redirect_to edit_goal_path(@goal), error: @goal.errors.full_messages.to_sentence
    end
  end

  private
    def index_scope(scope)
      case @type
      when "huchas" then scope.visible.sinking_funds
      when "metas" then scope.visible.excluding_sinking_funds
      else scope.archived
      end
    end

    # La meta con su avance y los datos de la pestaña abierta: las aportaciones
    # y el formulario de una nueva, o las tareas del plan o los hitos con el
    # alta y el que se edita en línea (?editar=). También lo usan las acciones
    # anidadas al fallar, con el registro que no se pudo guardar.
    def load_goal_page(id, tab: params[:pestana], contribution: nil, new_step: nil, editing: nil)
      @tab = tab.presence_in(TABS) || TABS.first
      @goal = Goal.with_progress(Current.household.goals.where(id: id)).first || raise(ActiveRecord::RecordNotFound)
      case @tab
      when "aportaciones"
        @contributions = Contribution.where(goal_id: @goal.id).recent_first
          .includes(linked_transaction: %i[ account category ]).to_a
        @contribution = contribution || (Contribution.new(goal: @goal) if @goal.from_contributions?)
      when "plan" then load_steps(GoalTask, new_step, editing)
      when "hitos" then load_steps(Milestone, new_step, editing)
      end
    end

    # Tareas o hitos de la meta, el formulario de alta y el que se edita: el
    # que falló al guardar (con sus errores) o el de ?editar=
    def load_steps(model, new_step, failed)
      @steps = model.where(goal_id: @goal.id).ordered.to_a
      @editing = failed || @steps.find { |step| step.id.to_s == params[:editar].to_s }
      @steps.map! { |step| step.id == failed.id ? failed : step } if failed
      @new_step = new_step || model.new(goal: @goal)
    end

    def set_goal
      @goal = Current.household.goals.find(params[:id])
    end

    def goal_params
      params.expect(goal: %i[ name kind progress_source account_id target_input starting_input priority starts_on target_on
                                status notes ])
    end
end
