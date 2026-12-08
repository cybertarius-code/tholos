require "rails_helper"

# Objetivo de ingresos del mes (US-0304)
RSpec.describe Budget, "objetivo de ingresos" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:usd) { create(:account, household: household, name: "USD", currency: "USD") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

  def income(cents, category: salary, account: checking, date: Date.new(2026, 11, 10), **attributes)
    create(:transaction, account: account, category: category, amount_cents: cents, date: date, **attributes)
  end

  it "guarda el objetivo escrito con separador de miles y lo quita si se deja vacío" do
    budget.update!(income_goal_input: "3.000")
    expect(budget.reload.income_goal_cents).to eq(300_000)

    budget.update!(income_goal_input: "")
    expect(budget.reload.income_goal_cents).to be_nil
  end

  it "no admite un objetivo negativo ni que no sea un importe" do
    expect(budget.update(income_goal_input: "-100")).to be(false)
    expect(budget.update(income_goal_input: "mucho")).to be(false)
    expect(budget.errors[:income_goal]).to be_present
  end

  it "el ejemplo de la historia: 2.100 € de 3.000 € es el 70 %" do
    budget.update!(income_goal_input: "3000")
    income(150_000)
    income(60_000, status: "pending")

    overview = BudgetOverview.new(budget)
    expect(overview.income_cents).to eq(210_000)
    expect(overview.income_percent).to eq(70)
  end

  it "suma con signo y los positivos sin categoría; fuera lo programado, transferencias, gastos y otras monedas" do
    income(200_000)
    income(-10_000)
    income(5_000, category: nil)
    income(-3_000, category: nil)
    income(99_000, status: "scheduled")
    income(1_000, category: groceries)
    income(80_000, account: usd)
    income(50_000, date: Date.new(2026, 12, 1))

    overview = BudgetOverview.new(budget)
    expect(overview.income_cents).to eq(195_000)
    expect(overview.other_currency_income).to eq("USD" => 80_000)
  end

  it "sin objetivo no hay porcentaje" do
    expect(BudgetOverview.new(budget).income_percent).to be_nil
  end
end
