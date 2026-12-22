require "rails_helper"

# Invariante del libro mayor (ADR-0014): en un periodo,
#   Δ saldo total de todas las cuentas = ingresos − gastos + ajustes
# porque una transferencia suma cero dentro del hogar. Solo vale con una moneda:
# entre monedas, cada lado lleva su importe (US-0611, ADR-0021). Los importes llevan
# signo, así que "ingresos − gastos" es la suma de los movimientos que no son
# transferencia ni ajuste (una devolución en una categoría de gasto resta gasto).
RSpec.describe "Invariante del libro mayor (ADR-0014)" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, opening_balance_cents: 150_000) }
  let(:savings) { create(:account, household: household, kind: "savings", opening_balance_cents: 500_000) }
  let(:card) { create(:account, :credit_card, household: household, opening_balance_cents: -30_000) }
  let(:accounts) { [ checking, savings, card ] }
  let(:groceries) { create(:category, household: household) }
  let(:salary) { create(:category, :income, household: household) }

  let(:from) { Date.new(2026, 11, 1) }
  let(:to) { Date.new(2026, 11, 30) }

  def total_balance(on:)
    accounts.sum { |account| account.reload.balance_cents(on: on) }
  end

  # Lo que cuenta en el saldo del periodo: conciliado y con fecha dentro
  def period_movements
    Transaction.where(household: household, date: from..to).cleared
  end

  def income_minus_expenses
    period_movements.income_and_expense.sum(:amount_cents)
  end

  def adjustments
    period_movements.where(adjustment: true).sum(:amount_cents)
  end

  def assert_invariant
    delta = total_balance(on: to) - total_balance(on: from - 1)
    expect(delta).to eq(income_minus_expenses + adjustments)
  end

  it "se cumple con ingresos, gastos, devoluciones, transferencias, ajustes y movimientos fuera del saldo" do
    # Antes del periodo: no cuenta en la variación
    create(:transaction, account: checking, category: groceries, amount_cents: -9_999, date: from - 3)

    create(:transaction, account: checking, category: salary, amount_cents: 250_000, date: from + 1)
    create(:transaction, account: card, category: groceries, amount_cents: -8_450, date: from + 2)
    create(:transaction, account: card, category: groceries, amount_cents: 1_200, date: from + 3) # devolución
    create(:transaction, account: checking, amount_cents: -500, date: from + 4) # sin categoría

    Transfer.record!(household: household, from: checking, to: savings, amount_cents: 60_000, date: from + 5)
    Transfer.record!(household: household, from: checking, to: card, amount_cents: 7_250, date: from + 6) # pago de la tarjeta

    checking.adjust_balance!(to_cents: checking.balance_cents(on: from + 10) - 1_460, on: from + 10)
    savings.adjust_balance!(to_cents: savings.balance_cents(on: from + 12) + 300, on: from + 12)

    # No entran en el saldo actual: pendiente, programado, y después del periodo
    create(:transaction, account: checking, category: groceries, amount_cents: -4_000, date: from + 15, status: "pending")
    create(:transaction, :scheduled, account: checking, category: salary, amount_cents: 250_000, date: to)
    create(:transaction, account: checking, category: groceries, amount_cents: -7_777, date: to + 1)

    assert_invariant
    expect(Transaction.where.not(transfer_id: nil).where(date: from..to).sum(:amount_cents)).to eq(0)
  end

  it "entre monedas, los dos lados no suman cero: cada cuenta cuadra en la suya" do
    dollars = create(:account, household: household, currency: "USD", opening_balance_cents: 100_000)
    transfer = Transfer.record!(household: household, from: dollars, to: checking, amount_cents: 100_000, to_amount_cents: 93_000, date: from)

    expect(transfer.legs.sum(&:amount_cents)).to eq(-7_000)
    expect(dollars.balance_cents(on: to)).to eq(0)
    expect(checking.balance_cents(on: to)).to eq(243_000)
    expect(income_minus_expenses).to eq(0)
  end

  it "se cumple con movimientos aleatorios" do
    rng = Random.new(RSpec.configuration.seed)

    40.times do
      date = from + rng.rand(0..(to - from).to_i)
      account = accounts.sample(random: rng)

      case rng.rand(4)
      when 0
        create(:transaction, account: account, date: date, category: [ groceries, salary, nil ].sample(random: rng),
                             amount_cents: [ -1, 1 ].sample(random: rng) * rng.rand(1..50_000))
      when 1
        source, target = accounts.sample(2, random: rng)
        Transfer.record!(household: household, from: source, to: target, amount_cents: rng.rand(1..50_000), date: date)
      when 2
        account.adjust_balance!(to_cents: account.balance_cents(on: date) + rng.rand(-5_000..5_000), on: date)
      when 3
        create(:transaction, :scheduled, account: account, date: date, amount_cents: -rng.rand(1..50_000))
      end
    end

    assert_invariant
  end
end
