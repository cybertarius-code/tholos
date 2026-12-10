require "rails_helper"

# Metas (US-0401)
RSpec.describe "Goals", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  def goal_params(**overrides)
    { goal: { name: "Fondo de emergencia", kind: "savings", target_input: "10.000", starts_on: "2026-12-09" }.merge(overrides) }
  end

  it "la galería sin metas ofrece crear la primera" do
    get goals_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("goals.index.empty_title"))
    expect(response.body).not_to include(I18n.t("coming_soon.title"))
  end

  it "crea una meta en el hogar actual" do
    expect { post goals_path, params: goal_params }.to change { household.goals.count }.by(1)

    expect(response).to redirect_to(goals_path)
    follow_redirect!
    expect(response.body).to include("Fondo de emergencia", "0 %")
  end

  it "una meta no válida vuelve al formulario con el error" do
    post goals_path, params: goal_params(target_input: "0")

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("debe ser mayor que cero")
  end

  it "edita, archiva y borra" do
    goal = create(:goal, household: household, name: "Viaje")

    patch goal_path(goal), params: { goal: { name: "Viaje a Japón", status: "archived" } }
    expect(goal.reload).to have_attributes(name: "Viaje a Japón", status: "archived")

    get goals_path
    expect(response.body).not_to include("Viaje a Japón")
    expect(response.body).to include("Ver 1 meta archivada")
    get goals_path(archivadas: 1)
    expect(response.body).to include("Viaje a Japón")

    expect { delete goal_path(goal) }.to change(Goal, :count).by(-1)
  end

  it "las metas de otro hogar no existen" do
    other = create(:goal)

    get edit_goal_path(other)
    expect(response).to have_http_status(:not_found)
    patch goal_path(other), params: { goal: { name: "x" } }
    expect(response).to have_http_status(:not_found)
  end

  it "crea una meta que sigue el saldo de una cuenta y lo enseña en la galería (US-0402)" do
    savings = create(:account, household: household, name: "Ahorro", kind: "savings", opening_balance_cents: 250_000)

    post goals_path, params: goal_params(progress_source: "account", account_id: savings.id)
    expect(Goal.last).to have_attributes(progress_source: "account", account_id: savings.id)

    follow_redirect!
    expect(response.body).to include("sigue Ahorro", "2.500,00 € de 10.000,00 €", "25 %")
  end

  it "rechaza vincular una cuenta de otro hogar (US-0402)" do
    other = create(:account, kind: "savings")

    expect { post goals_path, params: goal_params(progress_source: "account", account_id: other.id) }
      .not_to change(Goal, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "detalle (US-0403)" do
    around { |example| travel_to(Date.new(2026, 12, 10)) { example.run } }

    it "enseña %, restante, días y ritmo" do
      goal = create(:goal, household: household, name: "Fondo", target_cents: 1_000_000, starting_cents: 400_000,
                           target_on: Date.new(2027, 1, 19))

      get goal_path(goal)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("40 %", "4.000,00 € de 10.000,00 €", "6.000,00 €", "Faltan 40 días",
                                       "Ahorra ~4.566 €/mes", "En curso")
    end

    it "sin fecha objetivo, solo % y restante" do
      goal = create(:goal, household: household, name: "Fondo", target_cents: 1_000_000, starting_cents: 400_000)

      get goal_path(goal)

      expect(response.body).to include("40 %", "6.000,00 €")
      expect(response.body).not_to include("Faltan", "/mes")
    end

    it "una meta activa al 100 % pasa a completada al verla" do
      goal = create(:goal, household: household, target_cents: 50_000, starting_cents: 50_000)

      get goal_path(goal)

      expect(goal.reload).to be_completed
      expect(response.body).to include("Completada")
    end

    it "las pestañas Plan e Hitos empiezan vacías y una pestaña desconocida abre Aportaciones" do
      goal = create(:goal, household: household)

      get goal_path(goal, pestana: "plan")
      expect(response.body).to include(I18n.t("goals.tabs.plan.empty"))
      get goal_path(goal, pestana: "hitos")
      expect(response.body).to include(I18n.t("goals.tabs.milestones.empty"))
      get goal_path(goal, pestana: "otra")
      expect(response.body).to include(I18n.t("goals.tabs.contributions.new"))
    end

    it "la de otro hogar no existe" do
      get goal_path(create(:goal))
      expect(response).to have_http_status(:not_found)
    end
  end
end
