require "rails_helper"

# Hitos de una meta (US-0405)
RSpec.describe "Goal milestones", type: :request do
  include ActionView::RecordIdentifier

  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:goal) { create(:goal, household: household, name: "Fondo de emergencia") }

  before { sign_in_as(user) }

  it "añade un hito con fecha y lo enseña en la pestaña Hitos" do
    post goal_milestones_path(goal), params: { milestone: { name: "Mitad del objetivo", due_on: "2027-03-01" } }

    expect(response).to redirect_to(goal_path(goal, pestana: "hitos"))
    follow_redirect!
    expect(response.body).to include("Mitad del objetivo", "1 mar 2027", "Hito añadido.")
  end

  it "sin nombre vuelve a la pestaña con el error" do
    post goal_milestones_path(goal), params: { milestone: { name: " " } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Nuevo hito", "no puede estar en blanco")
  end

  it "marca un hito como conseguido o descartado y, al fallar, lo deja en edición" do
    milestone = goal.milestones.create!(name: "Mitad")

    patch goal_milestone_path(goal, milestone), params: { milestone: { status: "done" } }
    expect(milestone.reload).to be_done
    get goal_path(goal, pestana: "hitos")
    expect(response.body).to include("Conseguido")

    patch goal_milestone_path(goal, milestone), params: { milestone: { status: "discarded", name: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(%(id="#{dom_id(milestone)}_name"), "no puede estar en blanco")
    expect(milestone.reload).to be_done
  end

  it "borra un hito" do
    milestone = goal.milestones.create!(name: "Mitad")

    expect { delete goal_milestone_path(goal, milestone) }.to change(Milestone, :count).by(-1)
  end

  it "no toca hitos de metas de otro hogar" do
    milestone = create(:goal).milestones.create!(name: "Ajeno")

    patch goal_milestone_path(goal, milestone), params: { milestone: { status: "done" } }
    expect(response).to have_http_status(:not_found)
    expect(milestone.reload).to be_todo
  end
end
