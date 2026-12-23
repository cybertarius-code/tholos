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

    it "el total va en moneda base, con el tipo de hoy (US-0612)" do
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 12, 8), rate: "1.2500")
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 12, 10), rate: "2.0000") # mañana
      checking
      create(:account, household: household, name: "USD", currency: "USD", opening_balance_cents: 20_000)

      expect(overview.available_cents).to eq(100_000 + 16_000)
      expect(overview.available_without_sinking_funds_cents).to eq(116_000)
      expect(overview.available_without_rate).to be_empty
    end

    it "sin tipo de cambio, el total deja fuera los dólares y lo dice" do
      checking
      create(:account, household: household, name: "USD", currency: "USD", opening_balance_cents: 20_000)

      expect(overview.available_cents).to eq(100_000)
      expect(overview.available_without_rate).to eq("USD" => 20_000)
    end

    it "solo dólares y sin tipo: no hay total, en vez de cero" do
      create(:account, household: household, name: "USD", currency: "USD", opening_balance_cents: 20_000)

      expect(overview.available_cents).to be_nil
    end

    it "sin cuentas, vacío" do
      expect(overview.available_by_currency).to be_empty
      expect(overview.available_cents).to be_nil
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

  describe "metas y huchas (US-0410)" do
    let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings", opening_balance_cents: 400_000) }

    def goals!
      create(:goal, household: household, name: "Fondo", priority: "high", progress_source: "account", account_id: savings.id)
      create(:goal, household: household, name: "Piso", target_cents: 3_000_000, starting_cents: 0,
                    starts_on: today - 100, target_on: today + 100)
      fund = create(:goal, :sinking_fund, household: household, name: "Seguro", target_cents: 60_000)
      Contribution.create!(goal: fund, amount_input: "600", date: today)
      create(:goal, household: household, name: "Bici", status: "paused")
      create(:goal, household: household, name: "Vieja", status: "archived")
      vacation = create(:goal, :sinking_fund, household: household, name: "Vacaciones", target_cents: 100_000)
      Contribution.create!(goal: vacation, amount_input: "250", date: today)
    end

    it "cuenta por estado y enseña las que siguen en marcha, por prioridad" do
      goals!

      expect(overview.goal_counts).to include("on_track" => 2, "behind" => 1, "completed" => 1, "paused" => 1)
      expect(overview.top_goals.map(&:name)).to eq(%w[ Fondo Piso Vacaciones ])
      expect(overview.top_goals.first.progress).to eq(Rational(2, 5))
    end

    it "asignado a huchas y disponible sin huchas, en moneda base" do
      checking
      goals!

      expect(overview.assigned_to_sinking_funds_cents).to eq(85_000)
      expect(overview.available_without_sinking_funds_cents).to eq(500_000 - 85_000)
      expect(overview).to be_sinking_funds
    end

    it "sin metas, vacío y sin huchas" do
      expect(overview.goals).to be_empty
      expect(overview).not_to be_sinking_funds
    end

    it "las metas salen de una sola consulta, con los saldos que ya tiene el dashboard" do
      goals!
      overview.available_by_currency

      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { overview.goals.map(&:current_cents) }
      expect(queries).to eq(1)
    end
  end
end
