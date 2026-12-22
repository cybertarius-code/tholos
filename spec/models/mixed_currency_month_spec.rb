require "rails_helper"

# Un mes con movimientos en euros y en dólares (US-0612): informe, presupuesto y
# dashboard convierten igual y dan las mismas cifras.
RSpec.describe "Mes con dos monedas" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:usd) { create(:account, household: household, name: "Dólares", currency: "USD") }
  let(:subscriptions) { create(:category, household: household, name: "Suscripciones") }
  let(:gifts) { create(:category, household: household, name: "Regalos") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:budget) { household.budgets.create!(month: Date.new(2027, 1, 1), income_goal_input: "4.000") }
  let(:overview) { BudgetOverview.new(budget) }
  let(:report) { Reports::Monthly.new(household, Date.new(2027, 1, 1)) }
  let(:dashboard) { DashboardOverview.new(household, today: Date.new(2027, 1, 31)) }

  def movement(cents, account: checking, category: nil, date: Date.new(2027, 1, 15))
    create(:transaction, account: account, category: category, amount_cents: cents, date: date)
  end

  before do
    create(:exchange_rate, currency: "USD", date: Date.new(2027, 1, 15), rate: "1.0690")
    create(:exchange_rate, currency: "USD", date: Date.new(2027, 1, 22), rate: "1.1000")
    budget.lines.create!(category_id: subscriptions.id, amount_input: "15")
    movement(150_000, category: salary)
    movement(200_000, account: usd, category: salary)                                     # 1.870,91 €
    movement(-300, category: subscriptions)
    movement(-1_200, account: usd, category: subscriptions, date: Date.new(2027, 1, 23))  # sábado: tipo del viernes, 10,91 €
    movement(-5_345, account: usd, category: gifts)                                       # 50 €
    movement(1_069, account: usd, category: gifts)                                        # devolución de 10 €
    movement(-2_138, account: usd)                                                        # sin categoría, 20 €
  end

  it "los ingresos convertidos cuentan para el objetivo" do
    expect(overview.income_cents).to eq(150_000 + 187_091)
    expect(overview.converted_income).to eq("USD" => 200_000)
    expect(overview.other_currency_income).to be_empty
  end

  it "la suscripción de 12 $ consume su partida en euros" do
    expect(overview.rows.sole).to have_attributes(spent_cents: 300 + 1_091, state: "warning")
  end

  it "lo no presupuestado, con el importe convertido de cada movimiento" do
    expect(overview.unbudgeted_groups.map { |group| [ group.category, group.spent_cents ] }).to contain_exactly([ gifts, 4_000 ], [ nil, 2_000 ])
    expect(overview.converted_spend).to eq("USD" => 1_200 + 5_345 - 1_069 + 2_138)
  end

  it "informe, presupuesto y dashboard coinciden" do
    expect(report.expense_cents).to eq(1_391 + 4_000 + 2_000)
    expect(overview.spent_cents).to eq(report.expense_cents)
    expect(overview.income_cents).to eq(report.income_cents)
    expect(dashboard.month).to have_attributes(income_cents: report.income_cents, expense_cents: report.expense_cents)
    expect(dashboard.lines_at_risk.sole).to have_attributes(spent_cents: 1_391)
    expect(Reports::Yearly.new(household, 2027)).to have_attributes(income_cents: report.income_cents, expense_cents: report.expense_cents)
  end

  it "sin tipo ese día ni antes, queda fuera de los tres con su aviso" do
    movement(-7_000, account: usd, category: gifts, date: Date.new(2027, 1, 4))

    expect(report.expense_cents).to eq(7_391)
    expect(overview.spent_cents).to eq(7_391)
    expect(overview.other_currency_spend).to eq("USD" => 7_000)
    expect(report.other_currencies).to eq("USD" => { income: 0, expense: 7_000 })
  end
end
