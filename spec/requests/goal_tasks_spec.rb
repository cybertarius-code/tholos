require "rails_helper"

# Plan de acción de una meta (US-0404)
RSpec.describe "Goal tasks", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:goal) { create(:goal, household: household, name: "Fondo de emergencia") }

  before { sign_in_as(user) }

  it "añade una tarea y la enseña en la pestaña Plan" do
    post goal_tasks_path(goal), params: { goal_task: { name: "Abrir cuenta de ahorro", kind: "one_time", due_on: "2027-01-15" } }

    expect(response).to redirect_to(goal_path(goal, pestana: "plan"))
    follow_redirect!
    expect(response.body).to include("Abrir cuenta de ahorro", "15 ene 2027", "Tarea añadida al plan.")
  end

  it "una tarea recurrente se marca como tal" do
    goal.tasks.create!(name: "Transferir 500 €", kind: "recurring")

    get goal_path(goal, pestana: "plan")
    expect(response.body).to include("Transferir 500 €", "Recurrente")
  end

  it "sin nombre vuelve a la pestaña con el error" do
    post goal_tasks_path(goal), params: { goal_task: { name: "" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Nueva tarea", "no puede estar en blanco")
  end

  it "?editar= abre el formulario de esa tarea en su sitio" do
    task = goal.tasks.create!(name: "Abrir cuenta")

    get goal_path(goal, pestana: "plan", editar: task.id)
    expect(response.body).to include(%(id="#{ActionView::RecordIdentifier.dom_id(task)}_name"), "Eliminar tarea")
  end

  it "cambia el estado y, al fallar, deja la tarea en edición con el error" do
    task = goal.tasks.create!(name: "Abrir cuenta")

    patch goal_task_path(goal, task), params: { goal_task: { status: "done" } }
    expect(task.reload).to be_done

    patch goal_task_path(goal, task), params: { goal_task: { name: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(%(id="#{ActionView::RecordIdentifier.dom_id(task)}_name"), "no puede estar en blanco")
    expect(task.reload.name).to eq("Abrir cuenta")
  end

  it "borra una tarea" do
    task = goal.tasks.create!(name: "Abrir cuenta")

    expect { delete goal_task_path(goal, task) }.to change(GoalTask, :count).by(-1)
    expect(response).to redirect_to(goal_path(goal, pestana: "plan"))
  end

  it "no toca tareas de metas de otro hogar" do
    foreign = create(:goal)
    task = foreign.tasks.create!(name: "Ajena")

    patch goal_task_path(foreign, task), params: { goal_task: { status: "done" } }
    expect(response).to have_http_status(:not_found)
    patch goal_task_path(goal, task), params: { goal_task: { status: "done" } }
    expect(response).to have_http_status(:not_found)
    expect(task.reload).to be_todo
  end

  it "la pestaña Plan no hace N+1 con muchas tareas" do
    3.times { |i| goal.tasks.create!(name: "Tarea #{i}") }
    get goal_path(goal, pestana: "plan")
    few = count_queries { get goal_path(goal, pestana: "plan") }

    10.times { |i| goal.tasks.create!(name: "Más #{i}", due_on: Date.current) }
    expect(count_queries { get goal_path(goal, pestana: "plan") }).to eq(few)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
