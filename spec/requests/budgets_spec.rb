require "rails_helper"

# Presupuesto de un mes (US-0301)
RSpec.describe "Budgets", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:groceries) { create(:category, household: household, name: "Supermercado") }
  let!(:leisure) { create(:category, household: household, name: "Ocio") }
  let!(:cinema) { create(:category, household: household, name: "Cine", parent: leisure) }

  before do
    travel_to Date.new(2026, 11, 17)
    sign_in_as(user)
  end

  it "/presupuesto lleva al mes en curso" do
    get budgets_path
    expect(response).to redirect_to(budget_path("2026-11"))
  end

  it "un mes sin presupuesto ofrece crearlo" do
    get budget_path("2026-11")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("budgets.show.empty", month: "noviembre 2026"), I18n.t("budgets.show.create"))
  end

  it "un mes mal escrito es 404" do
    get budget_path("noviembre")
    expect(response).to have_http_status(:not_found)
  end

  it "crea el presupuesto del mes en día 1, y crearlo otra vez no duplica" do
    post budgets_path, params: { month: "2026-11" }
    expect(response).to redirect_to(budget_path("2026-11"))

    post budgets_path, params: { month: "2026-11" }
    expect(Budget.where(household_id: household.id).pluck(:month)).to eq([ Date.new(2026, 11, 1) ])
  end

  context "con presupuesto" do
    let!(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

    it "añade una partida y la edita" do
      post budget_lines_path(budget), params: { budget_line: { category_id: groceries.id, amount_input: "300" } }
      line = BudgetLine.where(budget_id: budget.id).sole
      expect(line.amount_cents).to eq(30_000)

      get edit_budget_line_path(budget, line), headers: { "Turbo-Frame" => "budget_line_#{line.id}" }
      expect(response.body).to include(%(<turbo-frame id="budget_line_#{line.id}">), "300,00")

      patch budget_line_path(budget, line), params: { budget_line: { amount_input: "320,50" } }
      expect(line.reload.amount_cents).to eq(32_050)
    end

    it "una categoría no elegible no se añade" do
      post budget_lines_path(budget), params: { budget_line: { category_id: leisure.id, amount_input: "100" } }

      expect(flash[:error]).to include(I18n.t("activerecord.errors.models.budget_line.attributes.category_id.has_children"))
      expect(BudgetLine.where(budget_id: budget.id)).to be_empty
    end

    it "el padre con hijas suma las partidas de sus hijas y no se ofrece para añadir" do
      budget.lines.create!(category_id: cinema.id, amount_input: "40")

      get budget_path(budget)
      expect(response.body).to include("Ocio", "Cine", "40,00 €")
      expect(response.body).not_to include(%(<option value="#{leisure.id}"))
      expect(response.body).to include(%(<option value="#{groceries.id}"))
    end

    it "quita una partida" do
      line = budget.lines.create!(category_id: groceries.id, amount_input: "300")

      delete budget_line_path(budget, line)
      expect(BudgetLine.exists?(line.id)).to be(false)
    end

    it "no toca el presupuesto de otro hogar" do
      other = create(:household).budgets.create!(month: Date.new(2026, 11, 1))
      line = other.lines.create!(category: create(:category, household: other.household), amount_cents: 100)

      patch budget_line_path("2026-11", line), params: { budget_line: { amount_input: "1" } }
      expect(response).to have_http_status(:not_found)
      expect(line.reload.amount_cents).to eq(100)
    end
  end

  it "la navegación enlaza a /presupuesto" do
    get dashboard_path
    expect(response.body).to include(%(href="#{budgets_path}"))
  end

  it "avisa al crear la primera hija de una categoría con partida" do
    budget = household.budgets.create!(month: Date.new(2026, 11, 1))
    budget.lines.create!(category_id: groceries.id, amount_input: "300")

    post categories_path, params: { category: { name: "Fruta", parent_id: groceries.id, kind: "expense", color: "navy", icon: "tag" } }
    expect(flash[:info]).to eq(I18n.t("categories.budget_lines_moved", count: 1, name: "Fruta"))
  end

  describe "copiar del mes anterior (US-0302)" do
    let!(:october) { household.budgets.create!(month: Date.new(2026, 10, 1)) }

    before { october.lines.create!(category_id: groceries.id, amount_input: "300") }

    it "el mes vacío ofrece copiar del anterior, que crea el presupuesto con sus partidas" do
      get budget_path("2026-11")
      expect(response.body).to include(I18n.t("budgets.show.copy", month: "octubre 2026"))

      post budget_copy_path("2026-11")
      november = Budget.find_by!(household_id: household.id, month: Date.new(2026, 11, 1))
      expect(response).to redirect_to(budget_path(november))
      expect(flash[:success]).to eq(I18n.t("budgets.copies.create.success", count: 1, month: "octubre 2026"))
      expect(BudgetLine.where(budget_id: november.id).pluck(:category_id)).to eq([ groceries.id ])
    end

    it "sin presupuesto anterior lo dice" do
      post budget_copy_path("2026-09")
      expect(flash[:info]).to eq(I18n.t("budgets.copies.create.no_previous"))
    end
  end

  describe "objetivo de ingresos (US-0304)" do
    let!(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

    it "sin objetivo no hay tarjeta de progreso, solo la opción de fijarlo" do
      get budget_path(budget)
      expect(response.body).to include(I18n.t("budgets.income_goal.set"))
      expect(response.body).not_to include("data-income-goal")
    end

    it "fija el objetivo y muestra el progreso y lo que falta" do
      salary = household.categories.create!(name: "Nómina", kind: "income", color: "green", icon: "salary")
      create(:transaction, account: create(:account, household: household), category: salary, amount_cents: 210_000,
                           date: Date.new(2026, 11, 10))

      patch budget_path(budget), params: { budget: { income_goal_input: "3000" } }
      expect(response).to redirect_to(budget_path(budget))

      follow_redirect!
      expect(response.body).to include("data-income-goal", "2.100,00 € de 3.000,00 €", "70 %",
                                       I18n.t("budgets.income_goal.missing", amount: "900,00 €"))
    end

    it "un objetivo no válido vuelve a la página con el error" do
      patch budget_path(budget), params: { budget: { income_goal_input: "-5" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t("activerecord.errors.models.budget.attributes.income_goal.must_not_be_negative"))
    end
  end

  describe "ahorro y deuda (US-0310)" do
    let!(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }
    let!(:savings) { create(:account, household: household, name: "Ahorro Naranja", kind: "savings") }
    let!(:checking) { create(:account, household: household, name: "Corriente") }

    it "añade una partida por cuenta y la muestra en su sección, fuera del gasto" do
      post budget_lines_path(budget), params: { budget_line: { account_id: savings.id, amount_input: "300" } }
      expect(BudgetLine.where(budget_id: budget.id).sole).to have_attributes(account_id: savings.id, category_id: nil)

      get budget_path(budget)
      expect(response.body).to include(I18n.t("budgets.savings.title"), "Ahorro Naranja", "300,00 €")
      expect(response.body).not_to include(%(<option value="#{checking.id}"))
    end

    it "una cuenta corriente no se admite" do
      post budget_lines_path(budget), params: { budget_line: { account_id: checking.id, amount_input: "300" } }
      expect(flash[:error]).to include(I18n.t("activerecord.errors.models.budget_line.attributes.account_id.wrong_kind"))
    end
  end

  describe "no presupuestados (US-0308)" do
    let(:account) { create(:account, household: household, name: "Corriente") }

    it "muestra el gasto sin partida, con enlace para presupuestar su categoría y para categorizar lo que no tiene" do
      budget = household.budgets.create!(month: Date.new(2026, 11, 1))
      create(:transaction, account: account, category: groceries, amount_cents: -3_000, date: Date.new(2026, 11, 5), payee: "Mercadona")
      uncategorized = create(:transaction, account: account, category: nil, amount_cents: -900, date: Date.new(2026, 11, 6))

      get budget_path(budget)
      expect(response.body).to include(I18n.t("budgets.unbudgeted.title"), "Mercadona", "Supermercado",
                                       I18n.t("budgets.unbudgeted.no_category"), edit_transaction_path(uncategorized),
                                       budget_path(budget, categoria: groceries.id, anchor: "add_budget_line"))
    end

    it "el enlace de presupuestar preselecciona la categoría" do
      budget = household.budgets.create!(month: Date.new(2026, 11, 1))

      get budget_path(budget, categoria: groceries.id)
      expect(response.body).to match(/<option value="#{groceries.id}" selected="selected">/)
    end

    it "un mes sin presupuesto no tiene lista, solo la invitación a crearlo" do
      create(:transaction, account: account, category: groceries, amount_cents: -3_000, date: Date.new(2026, 11, 5))

      get budget_path("2026-11")
      expect(response.body).not_to include(I18n.t("budgets.unbudgeted.title"))
      expect(response.body).to include(I18n.t("budgets.show.create"))
    end
  end
end
