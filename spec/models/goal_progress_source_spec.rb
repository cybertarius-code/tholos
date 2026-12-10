require "rails_helper"

# Fuente del progreso de una meta (US-0402, PRD-F4 §5)
RSpec.describe Goal, "fuente del progreso" do
  let(:household) { create(:household, base_currency: "EUR") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings", opening_balance_cents: 400_000) }
  let(:loan) { create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000) }

  def goal(**attributes)
    household.goals.create!(name: "Meta", kind: "savings", target_input: "10.000", **attributes)
  end

  it "build_up con cuenta: el saldo actual de la cuenta (conciliado hasta hoy)" do
    create(:transaction, account: savings, amount_cents: 50_000, date: Date.current)
    create(:transaction, account: savings, amount_cents: 99_900, date: Date.current, status: "scheduled")

    expect(goal(progress_source: "account", account_id: savings.id).current_cents).to eq(450_000)
  end

  it "pay_down con cuenta: deuda al empezar − deuda actual (los pasivos tienen saldo negativo)" do
    debt_goal = goal(kind: "debt_payoff", progress_source: "account", account_id: loan.id)
    expect(debt_goal).to have_attributes(starting_cents: 800_000, current_cents: 0)

    create(:transaction, account: loan, amount_cents: 30_000, date: Date.current)
    expect(described_class.find(debt_goal.id).current_cents).to eq(30_000)
  end

  it "build_up con aportaciones: el importe inicial (las aportaciones llegan en US-0406)" do
    expect(goal(starting_input: "1.500").current_cents).to eq(150_000)
  end

  it "pay_down con aportaciones: lo amortizado, sin contar la deuda inicial" do
    expect(goal(kind: "debt_payoff", starting_input: "8.000").current_cents).to eq(0)
  end

  it "al vincular un préstamo propone la deuda actual como importe inicial y, sin objetivo, liquidarla" do
    debt_goal = household.goals.create!(name: "Préstamo", kind: "debt_payoff", progress_source: "account",
                                        account_id: loan.id, target_input: "", starting_input: "")
    expect(debt_goal).to have_attributes(starting_cents: 800_000, target_cents: 800_000)
  end

  it "respeta el importe inicial y el objetivo escritos" do
    debt_goal = household.goals.create!(name: "Préstamo", kind: "debt_payoff", progress_source: "account",
                                        account_id: loan.id, target_input: "5.000", starting_input: "9.000")
    expect(debt_goal).to have_attributes(starting_cents: 900_000, target_cents: 500_000)
  end

  it "la meta toma la moneda de la cuenta y vuelve a la base al dejar de seguirla" do
    usd = create(:account, household: household, kind: "savings", currency: "USD")
    linked = goal(progress_source: "account", account_id: usd.id)
    expect(linked.currency).to eq("USD")

    linked.update!(progress_source: "contributions")
    expect(linked).to have_attributes(account_id: nil, currency: "EUR")
  end

  it "rechaza una cuenta de otro hogar, cerrada o del tipo equivocado" do
    other = create(:account, kind: "savings")
    closed = create(:account, :closed, household: household, kind: "savings")

    expect(household.goals.new(name: "M", kind: "savings", target_input: "1", progress_source: "account", account_id: other.id)
      .tap(&:validate).errors[:account_id]).to include("no es válido")
    expect(household.goals.new(name: "M", kind: "savings", target_input: "1", progress_source: "account", account_id: closed.id)
      .tap(&:validate).errors[:account_id]).to include("está cerrada")
    expect(household.goals.new(name: "M", kind: "savings", target_input: "1", progress_source: "account", account_id: loan.id)
      .tap(&:validate).errors[:account_id]).to include("no puede ser una tarjeta ni un préstamo para acumular")
    expect(household.goals.new(name: "M", kind: "debt_payoff", target_input: "1", progress_source: "account", account_id: savings.id)
      .tap(&:validate).errors[:account_id]).to include("debe ser una tarjeta o un préstamo para amortizar")
  end

  it "cambiar de fuente recalcula el avance con la nueva" do
    linked = goal(progress_source: "account", account_id: savings.id, starting_input: "100")
    expect(linked.current_cents).to eq(400_000)

    linked.update!(progress_source: "contributions")
    expect(described_class.find(linked.id).current_cents).to eq(10_000)
  end

  it "la cuenta vinculada no se puede borrar" do
    goal(progress_source: "account", account_id: savings.id)
    expect(savings.destroy).to be(false)
  end

  it "load_progress calcula los saldos de varias metas en una consulta, sin N+1" do
    goal(progress_source: "account", account_id: savings.id)
    goal(kind: "debt_payoff", progress_source: "account", account_id: loan.id)
    goal(starting_input: "5")

    goals = household.goals.strict_loading.to_a
    queries = count_queries { described_class.load_progress(goals).map(&:current_cents) }

    expect(queries).to eq(3) # cuentas, saldos y aportaciones
    expect(goals.map(&:current_cents)).to contain_exactly(400_000, 0, 500)
  end

  it "load_progress reutiliza las cuentas y los saldos ya calculados" do
    goal(progress_source: "account", account_id: savings.id)
    accounts = Account.where(household_id: household.id).to_a
    balances = Account.balances_for(accounts)
    goals = household.goals.strict_loading.to_a

    expect(count_queries { described_class.load_progress(goals, accounts: accounts, balances: balances) }).to eq(0)
    expect(goals.sole.current_cents).to eq(400_000)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
