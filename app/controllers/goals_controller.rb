# Metas y huchas (US-0401): galería, detalle con el progreso (US-0403), alta,
# edición, archivo y borrado
class GoalsController < ApplicationController
  TABS = %w[ aportaciones plan hitos ].freeze

  before_action :set_goal, only: %i[ edit update destroy ]

  # Las archivadas, aparte (?archivadas=1)
  def index
    @archived = params[:archivadas].present?
    scope = Current.household.goals
    @archived_count = scope.archived.count unless @archived
    @goals = Goal.with_progress((@archived ? scope.archived : scope.visible).ordered)
  end

  # Pestañas Aportaciones / Plan / Hitos (?pestana=); Plan e Hitos llegan en IT-12
  def show
    load_goal_page(params[:id])
  end

  def new
    @goal = Current.household.goals.new(kind: params[:kind].presence_in(Goal::KINDS) || "savings", starts_on: Date.current)
  end

  def create
    @goal = Current.household.goals.new(goal_params)

    if @goal.save
      redirect_to goals_path, success: t(".success")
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
      redirect_to goals_path, success: t(".success")
    else
      redirect_to edit_goal_path(@goal), error: @goal.errors.full_messages.to_sentence
    end
  end

  private
    # La meta con su avance, sus aportaciones y el formulario de una nueva
    # (también lo usa Goals::ContributionsController al fallar el alta)
    def load_goal_page(id, tab: params[:pestana], contribution: nil)
      @tab = tab.presence_in(TABS) || TABS.first
      @goal = Goal.with_progress(Current.household.goals.where(id: id)).first || raise(ActiveRecord::RecordNotFound)
      @contributions = Contribution.where(goal_id: @goal.id).recent_first
        .includes(linked_transaction: %i[ account category ]).to_a
      @contribution = contribution || (Contribution.new(goal: @goal) if @goal.from_contributions?)
    end

    def set_goal
      @goal = Current.household.goals.find(params[:id])
    end

    def goal_params
      params.expect(goal: %i[ name kind progress_source account_id target_input starting_input priority starts_on target_on
                                status notes ])
    end
end
