require "rails_helper"

# Real vs presupuesto por partida (US-0303)
RSpec.describe BudgetOverview do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:usd) { create(:account, household: household, name: "USD", currency: "USD") }
  let(:restaurants) { create(:category, household: household, name: "Restaurantes") }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:cinema) { create(:category, household: household, name: "Cine", parent: leisure) }
  let(:theatre) { create(:category, household: household, name: "Teatro", parent: leisure) }
  let(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

  def spend(category, cents, date: Date.new(2026, 11, 10), account: checking, **attributes)
    create(:transaction, account: account, category: category, amount_cents: -cents, date: date, **attributes)
  end

  def row_for(overview, category)
    overview.rows.flat_map { |row| [ row, *row.children ] }.find { |row| row.category == category }
  end

  describe "BudgetLine.state_for" do
    {
      [ 20_000, 0 ] => "unused",
      [ 20_000, -500 ] => "unused",
      [ 20_000, 15_800 ] => "on_track",
      [ 20_000, 16_000 ] => "warning",
      [ 20_000, 20_000 ] => "warning",
      [ 20_000, 20_200 ] => "over",
      [ 0, 100 ] => "over",
      [ 0, 0 ] => "unused"
    }.each do |(budgeted, actual), state|
      it "#{actual} de #{budgeted} → #{state}" do
        expect(BudgetLine.state_for(budgeted, actual)).to eq(state)
      end
    end

    it "una partida de 0 € no tiene porcentaje" do
      expect(BudgetLine.percent_for(0, 100)).to be_nil
      expect(BudgetLine.percent_for(20_000, 17_000)).to eq(85)
    end
  end

  it "el ejemplo de la historia: 170 € de 200 €, quedan 30 €, 85 %, cerca del límite" do
    budget.lines.create!(category_id: restaurants.id, amount_input: "200")
    spend(restaurants, 12_000)
    spend(restaurants, 5_000)

    row = row_for(described_class.new(budget), restaurants)
    expect(row).to have_attributes(actual_cents: 17_000, remaining_cents: 3_000, percent: 85, state: "warning")
  end

  it "solo cuenta lo conciliado o pendiente del mes, sin transferencias ni ajustes" do
    budget.lines.create!(category_id: restaurants.id, amount_input: "200")
    spend(restaurants, 1_000)
    spend(restaurants, 2_000, status: "pending")
    spend(restaurants, 4_000, status: "scheduled")
    spend(restaurants, 8_000, date: Date.new(2026, 10, 31))
    spend(restaurants, 16_000, date: Date.new(2026, 12, 1))
    Transfer.record!(household: household, from: checking, to: savings, amount_cents: 50_000, date: Date.new(2026, 11, 5))
    create(:transaction, account: checking, amount_cents: -1_460, adjustment: true, date: Date.new(2026, 11, 6))

    expect(row_for(described_class.new(budget), restaurants).actual_cents).to eq(3_000)
  end

  it "una devolución resta del gasto" do
    budget.lines.create!(category_id: restaurants.id, amount_input: "200")
    spend(restaurants, 6_000)
    create(:transaction, account: checking, category: restaurants, amount_cents: 2_000, date: Date.new(2026, 11, 12))

    expect(row_for(described_class.new(budget), restaurants).actual_cents).to eq(4_000)
  end

  it "el padre con hijas suma partidas y gasto de sus hijas; lo apuntado en el padre no entra en su fila" do
    budget.lines.create!(category_id: cinema.id, amount_input: "40")
    budget.lines.create!(category_id: theatre.id, amount_input: "60")
    spend(cinema, 3_000)
    spend(theatre, 7_000)
    spend(leisure, 9_900)

    overview = described_class.new(budget)
    parent = row_for(overview, leisure)
    expect(parent).to be_parent
    expect(parent).to have_attributes(budgeted_cents: 10_000, actual_cents: 10_000, state: "warning")
    expect(row_for(overview, theatre).state).to eq("over")
    expect(overview.spent_in_lines_cents).to eq(10_000)
  end

  it "deja fuera los gastos en otra moneda y los suma en el aviso" do
    budget.lines.create!(category_id: restaurants.id, amount_input: "200")
    spend(restaurants, 3_000)
    spend(restaurants, 2_500, account: usd)

    overview = described_class.new(budget)
    expect(row_for(overview, restaurants).actual_cents).to eq(3_000)
    expect(overview.other_currency_spend).to eq("USD" => 2_500)
  end

  it "no mezcla otros hogares" do
    budget.lines.create!(category_id: restaurants.id, amount_input: "200")
    create(:transaction, amount_cents: -9_999, date: Date.new(2026, 11, 10))

    expect(row_for(described_class.new(budget), restaurants).actual_cents).to eq(0)
  end
end
