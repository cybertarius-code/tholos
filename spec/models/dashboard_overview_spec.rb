require "rails_helper"

# Tarjetas del dashboard (US-0307)
RSpec.describe DashboardOverview do
  let(:household) { create(:household) }
  let(:today) { Date.new(2026, 12, 9) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:restaurants) { create(:category, household: household, name: "Restaurantes") }
  let(:clothes) { create(:category, household: household, name: "Ropa") }
  let(:gifts) { create(:category, household: household, name: "Regalos") }

  subject(:overview) { described_class.new(household, today: today) }

  def spend(category, cents, date: Date.new(2026, 12, 5), **attributes)
    create(:transaction, account: checking, category: category, amount_cents: -cents, date: date, **attributes)
  end

  describe "saldo disponible" do
    it "suma las cuentas abiertas de activo por moneda, con tarjetas y préstamos aparte" do
      checking
      create(:account, household: household, name: "Ahorro", kind: "savings", opening_balance_cents: 500_000)
      create(:account, household: household, name: "USD", currency: "USD", opening_balance_cents: 20_000)
      create(:account, :credit_card, household: household, name: "Visa", opening_balance_cents: -30_000)
      create(:account, household: household, name: "Vieja", status: "closed", opening_balance_cents: 0)
      spend(groceries, 4_000)
      spend(groceries, 9_000, status: "pending")

      expect(overview.available_by_currency).to eq("EUR" => 596_000, "USD" => 20_000)
      expect(overview.liabilities_by_currency).to eq("EUR" => -30_000)
    end

    it "sin cuentas, vacío" do
      expect(overview.available_by_currency).to be_empty
    end
  end

  it "el mes en curso viene de Reports::Monthly" do
    spend(groceries, 4_000)
    create(:transaction, account: checking, amount_cents: 250_000, date: Date.new(2026, 12, 1))

    expect(overview.month).to have_attributes(month: Date.new(2026, 12, 1), income_cents: 250_000, expense_cents: 4_000)
  end

  describe "partidas en riesgo" do
    it "sin presupuesto del mes, ninguna" do
      expect(overview.budget).to be_nil
      expect(overview.lines_at_risk).to eq([])
    end

    it "las cerca del límite o excedidas, de más a menos consumo, como mucho 5" do
      budget = household.budgets.create!(month: Date.new(2026, 12, 1))
      categories = [ groceries, restaurants, clothes, gifts ] + Array.new(3) { create(:category, household: household) }
      categories.each { |category| budget.lines.create!(category_id: category.id, amount_cents: 10_000) }
      spend(groceries, 8_500)       # 85 %, cerca del límite
      spend(restaurants, 12_000)    # 120 %, excedida
      spend(clothes, 5_000)         # 50 %, en rango
      categories.last(3).each_with_index { |category, index| spend(category, 9_000 + index * 100) }

      names = overview.lines_at_risk.map { |row| row.category.name }
      expect(names.size).to eq(5)
      expect(names.first).to eq("Restaurantes")
      expect(names).not_to include("Ropa", "Regalos")
      expect(overview.lines_at_risk.map(&:percent)).to eq(overview.lines_at_risk.map(&:percent).sort.reverse)
    end

    it "una partida de 0 € con gasto va primero" do
      budget = household.budgets.create!(month: Date.new(2026, 12, 1))
      budget.lines.create!(category_id: restaurants.id, amount_cents: 10_000)
      budget.lines.create!(category_id: gifts.id, amount_cents: 0)
      spend(restaurants, 15_000)
      spend(gifts, 100)

      expect(overview.lines_at_risk.map { |row| row.category.name }).to eq(%w[ Regalos Restaurantes ])
    end
  end

  it "últimos movimientos reales, los más recientes primero y sin programados" do
    old = spend(groceries, 100, date: Date.new(2026, 11, 1))
    recent = spend(groceries, 200, date: Date.new(2026, 12, 8))
    spend(groceries, 300, date: Date.new(2026, 12, 20), status: "scheduled")

    expect(overview.recent_transactions).to eq([ recent, old ])
    expect(overview.account_for(recent)).to eq(checking)
    expect(overview.category_for(recent)).to eq(groceries)
  end
end
