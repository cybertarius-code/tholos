require "rails_helper"

# Plan de acción de una meta (US-0404)
RSpec.describe GoalTask do
  let(:goal) { create(:goal, name: "Fondo de emergencia") }

  it "nace puntual y pendiente" do
    task = goal.tasks.create!(name: "  Abrir   cuenta de ahorro ")

    expect(task).to have_attributes(name: "Abrir cuenta de ahorro", kind: "one_time", status: "todo", due_on: nil, notes: nil)
  end

  it "admite los tres estados y la marca de recurrente" do
    task = goal.tasks.create!(name: "Transferir 500 €", kind: "recurring")

    expect(task).to be_recurring
    GoalTask::STATUSES.each { |status| expect(task.update(status: status)).to be(true) }
  end

  it "exige nombre y rechaza tipos o estados desconocidos" do
    task = goal.tasks.new(name: " ", kind: "monthly", status: "late")

    expect(task).not_to be_valid
    expect(task.errors.attribute_names).to contain_exactly(:name, :kind, :status)
  end

  it "la base de datos rechaza estados fuera de la lista" do
    task = goal.tasks.create!(name: "Abrir cuenta")

    expect { task.update_column(:status, "late") }.to raise_error(ActiveRecord::StatementInvalid, /goal_tasks_status_check/)
  end

  it "vencida: pendiente con la fecha pasada" do
    today = Date.new(2026, 12, 10)

    expect(goal.tasks.new(due_on: today - 1)).to be_overdue(today)
    expect(goal.tasks.new(due_on: today)).not_to be_overdue(today)
    expect(goal.tasks.new(due_on: today - 1, status: "done")).not_to be_overdue(today)
    expect(goal.tasks.new).not_to be_overdue(today)
  end

  it "ordena pendientes por fecha (sin fecha al final), después hechas y descartadas" do
    later = goal.tasks.create!(name: "Después", due_on: Date.new(2027, 3, 1))
    undated = goal.tasks.create!(name: "Sin fecha")
    sooner = goal.tasks.create!(name: "Antes", due_on: Date.new(2027, 1, 1))
    done = goal.tasks.create!(name: "Hecha", status: "done", due_on: Date.new(2026, 1, 1))
    discarded = goal.tasks.create!(name: "Descartada", status: "discarded")

    expect(GoalTask.where(goal_id: goal.id).ordered).to eq([ sooner, later, undated, done, discarded ])
  end

  it "se borra con su meta" do
    goal.tasks.create!(name: "Abrir cuenta")

    expect { goal.destroy! }.to change(GoalTask, :count).by(-1)
  end
end
