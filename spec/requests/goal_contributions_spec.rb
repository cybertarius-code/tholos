require "rails_helper"

# Aportaciones (US-0406)
RSpec.describe "Goal contributions", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:fund) { create(:goal, :sinking_fund, household: household, name: "Seguro del coche", target_cents: 60_000) }

  before { sign_in_as(user) }

  it "registra una aportación manual y la enseña en la pestaña" do
    post goal_contributions_path(fund), params: { contribution: { amount_input: "50", date: "2026-12-10", notes: "Diciembre" } }

    expect(response).to redirect_to(goal_path(fund, pestana: "aportaciones"))
    follow_redirect!
    expect(response.body).to include("50,00 € de 600,00 €", "Diciembre", "Aportación guardada.")
  end

  it "enlaza un movimiento existente y ya no lo vuelve a ofrecer" do
    checking = create(:account, household: household, name: "Corriente")
    payment = create(:transaction, account: checking, amount_cents: -60_000, payee: "Mapfre", date: Date.new(2026, 12, 5))

    get goal_path(fund)
    expect(response.body).to include("Mapfre · Corriente · −600,00 €")

    post goal_contributions_path(fund), params: { contribution: { transaction_id: payment.id, amount_input: "", date: "" } }
    expect(Contribution.last).to have_attributes(amount_cents: -60_000, transaction_id: payment.id)

    get goal_path(fund)
    expect(response.body).to include("Retirada")
    expect(response.body).not_to include(%(<option value="#{payment.id}"))
  end

  it "una aportación no válida vuelve a la pestaña con el error" do
    post goal_contributions_path(fund), params: { contribution: { amount_input: "0", date: "2026-12-10" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede ser cero")
  end

  it "rechaza un movimiento de otro hogar" do
    foreign = create(:transaction)

    post goal_contributions_path(fund), params: { contribution: { transaction_id: foreign.id } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(Contribution.count).to eq(0)
  end

  it "borra una aportación" do
    contribution = Contribution.create!(goal: fund, amount_input: "50", date: Date.current)

    expect { delete goal_contribution_path(fund, contribution) }.to change(Contribution, :count).by(-1)
  end

  it "una meta con aportaciones no se borra: se avisa para archivarla" do
    Contribution.create!(goal: fund, amount_input: "50", date: Date.current)

    delete goal_path(fund)
    expect(response).to redirect_to(edit_goal_path(fund))
    expect(Goal.exists?(fund.id)).to be(true)
  end

  it "las aportaciones de otro hogar no existen" do
    other = create(:goal, :sinking_fund)

    post goal_contributions_path(other), params: { contribution: { amount_input: "5" } }
    expect(response).to have_http_status(:not_found)
  end
end
