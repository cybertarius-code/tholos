require "rails_helper"

# Hitos de una meta (US-0405)
RSpec.describe Milestone do
  let(:goal) { create(:goal, name: "Fondo de emergencia") }

  it "nace pendiente y admite los tres estados" do
    milestone = goal.milestones.create!(name: " Mitad  del objetivo ", due_on: Date.new(2027, 3, 1))

    expect(milestone).to have_attributes(name: "Mitad del objetivo", status: "todo")
    Milestone::STATUSES.each { |status| expect(milestone.update(status: status)).to be(true) }
  end

  it "exige nombre y un estado conocido" do
    milestone = goal.milestones.new(name: "", status: "late")

    expect(milestone).not_to be_valid
    expect(milestone.errors.attribute_names).to contain_exactly(:name, :status)
  end

  it "la base de datos rechaza estados fuera de la lista" do
    milestone = goal.milestones.create!(name: "Mitad")

    expect { milestone.update_column(:status, "late") }.to raise_error(ActiveRecord::StatementInvalid, /milestones_status_check/)
  end

  it "en orden cronológico, sin fecha al final" do
    undated = goal.milestones.create!(name: "Algún día")
    later = goal.milestones.create!(name: "Mitad", due_on: Date.new(2027, 3, 1))
    sooner = goal.milestones.create!(name: "Primeros 1.000 €", due_on: Date.new(2026, 10, 1), status: "done")

    expect(Milestone.where(goal_id: goal.id).ordered).to eq([ sooner, later, undated ])
  end

  it "pendiente con la fecha pasada" do
    today = Date.new(2026, 12, 10)

    expect(goal.milestones.new(due_on: today - 1)).to be_overdue(today)
    expect(goal.milestones.new(due_on: today - 1, status: "done")).not_to be_overdue(today)
  end

  it "se borra con su meta" do
    goal.milestones.create!(name: "Mitad")

    expect { goal.destroy! }.to change(Milestone, :count).by(-1)
  end
end
