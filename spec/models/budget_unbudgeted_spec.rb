require "rails_helper"

# Gastos no presupuestados (US-0308)
RSpec.describe BudgetOverview, "no presupuestados" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:usd) { create(:account, household: household, name: "USD", currency: "USD") }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:gifts) { create(:category, household: household, name: "Regalo") }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:cinema) { create(:category, household: household, name: "Cine", parent: leisure) }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

  before do
    budget.lines.create!(category_id: groceries.id, amount_input: "300")
    budget.lines.create!(category_id: cinema.id, amount_input: "40")
  end

  def spend(category, cents, account: checking, date: Date.new(2026, 11, 10), **attributes)
    create(:transaction, account: account, category: category, amount_cents: -cents, date: date, **attributes)
  end

  def groups
    described_class.new(budget).unbudgeted_groups
  end

  it "lista el gasto de una categoría sin partida y no el de una con partida" do
    regalo = spend(gifts, 3_000, payee: "Regalo de Ana")
    spend(groceries, 9_000)

    expect(groups.map { |group| [ group.category, group.movements, group.spent_cents ] }).to eq([ [ gifts, [ regalo ], 3_000 ] ])
  end

  it "lo apuntado en un padre con hijas sale como (general)" do
    spend(leisure, 2_500)
    spend(cinema, 1_000)

    group = groups.sole
    expect(group.category).to eq(leisure)
    expect(group.general).to be(true)
  end

  it "el gasto sin categoría sale aparte; el ingreso sin categoría no" do
    create(:transaction, account: checking, category: nil, amount_cents: -1_200, date: Date.new(2026, 11, 3))
    create(:transaction, account: checking, category: nil, amount_cents: 5_000, date: Date.new(2026, 11, 4))

    group = groups.sole
    expect(group.category).to be_nil
    expect(group.spent_cents).to eq(1_200)
  end

  it "fuera: ingresos, transferencias, ajustes, programados, otros meses y otras monedas" do
    create(:transaction, account: checking, category: salary, amount_cents: 200_000, date: Date.new(2026, 11, 1))
    Transfer.record!(household: household, from: checking, to: savings, amount_cents: 30_000, date: Date.new(2026, 11, 5))
    create(:transaction, account: checking, amount_cents: -1_460, adjustment: true, date: Date.new(2026, 11, 6))
    spend(gifts, 4_000, status: "scheduled")
    spend(gifts, 4_000, date: Date.new(2026, 12, 1))
    spend(gifts, 4_000, account: usd)

    expect(groups).to be_empty
  end

  it "partidas + no presupuestado = gasto del mes, con devoluciones" do
    spend(groceries, 9_000)
    spend(cinema, 1_500)
    spend(leisure, 2_500)
    spend(gifts, 3_000)
    create(:transaction, account: checking, category: gifts, amount_cents: 500, date: Date.new(2026, 11, 12))
    create(:transaction, account: checking, category: nil, amount_cents: -700, date: Date.new(2026, 11, 13))

    overview = described_class.new(budget)
    total = -Transaction.actual.income_and_expense.where(household_id: household.id, date: budget.month_range, currency: "EUR")
      .where("category_id IS NULL OR category_id <> ?", salary.id).sum(:amount_cents)
    expect(overview.spent_in_lines_cents).to eq(10_500)
    expect(overview.unbudgeted_cents).to eq(5_700)
    expect(overview.spent_cents).to eq(total)
  end

  it "sin ninguna partida, todo el gasto es no presupuestado" do
    BudgetLine.where(budget_id: budget.id).delete_all
    spend(groceries, 9_000)

    expect(described_class.new(budget).unbudgeted_cents).to eq(9_000)
  end
end
