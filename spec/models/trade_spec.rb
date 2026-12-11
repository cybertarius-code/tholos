require "rails_helper"

# Operaciones de compra y venta (US-0502, ADR-0020)
RSpec.describe Trade do
  let(:household) { create(:household) }
  let(:broker) { create(:account, household: household, name: "Broker", kind: "investment", opening_balance_cents: 200_000) }
  let(:vwce) { create(:security, household: household, symbol: "VWCE") }

  def record(kind, quantity, amount, fee: "0", date: Date.new(2026, 12, 1), account: broker, security: vwce)
    Trade.new(household: household, account_id: account.id, security_id: security.id, kind: kind, date: date,
              quantity_input: quantity, amount_input: amount, fee_input: fee)
  end

  def record!(...)
    record(...).tap(&:save!)
  end

  def position(holding)
    holding.position(Trade.where(holding_id: holding.id).chronological.to_a)
  end

  it "una compra crea la posición, con la comisión en el coste, y baja el efectivo con un movimiento que no es gasto" do
    trade = record!("buy", "10", "950", fee: "1")
    holding = Holding.find(trade.holding_id)

    expect(holding).to have_attributes(account_id: broker.id, security_id: vwce.id, currency: "EUR", status: "open")
    expect(position(holding)).to have_attributes(quantity: 10, cost_cents: 95_100, average_cost_cents: 9510)
    movement = Transaction.find(trade.transaction_id)
    expect(movement).to have_attributes(amount_cents: -95_100, trade: true, status: "cleared", category_id: nil,
                                        payee: "Compra de VWCE", date: Date.new(2026, 12, 1))
    expect(broker.balance_cents).to eq(200_000 - 95_100)
    expect(Transaction.income_and_expense.where(id: movement.id)).to be_empty
  end

  it "vende parte: mantiene el coste medio y calcula la ganancia realizada" do
    buy = record!("buy", "10", "950", fee: "1")
    sell = record!("sell", "4", "420", fee: "1", date: Date.new(2026, 12, 5))
    holding = Holding.find(buy.holding_id)
    result = position(holding)

    expect(result.quantity).to eq(6)
    expect(result.cost_cents).to eq(57_060)
    expect(result.average_cost_cents).to eq(9510)
    # 420 − 1 − 4 × 95,10
    expect(result.realized_gain_cents).to eq(3_860)
    expect(result.gain_cents_for(sell)).to eq(3_860)
    expect(Transaction.find(sell.transaction_id).amount_cents).to eq(41_900)
  end

  it "vender todo deja la posición a cero y cerrada; una compra nueva la reabre" do
    buy = record!("buy", "0,5", "20000")
    record!("sell", "0.5", "25000", date: Date.new(2026, 12, 2))
    holding = Holding.find(buy.holding_id)

    expect(holding.reload.status).to eq("closed")
    expect(position(holding)).to have_attributes(quantity: 0, cost_cents: 0, realized_gain_cents: 500_000)

    record!("buy", "0,25", "10000", date: Date.new(2026, 12, 3))
    expect(holding.reload.status).to eq("open")
  end

  it "no permite vender más de lo que se tiene en esa fecha" do
    record!("buy", "6", "600", date: Date.new(2026, 12, 2))
    early = record("sell", "1", "100", date: Date.new(2026, 12, 1))
    too_much = record("sell", "7", "700", date: Date.new(2026, 12, 3))

    expect(early.save).to be(false)
    expect(too_much.save).to be(false)
    expect(too_much.errors.of_kind?(:quantity, :exceeds_position)).to be(true)
    expect(Transaction.where(trade: true).count).to eq(1)
  end

  it "no permite editar una compra antigua si la cantidad quedaría en negativo" do
    buy = record!("buy", "10", "1000")
    record!("sell", "8", "900", date: Date.new(2026, 12, 5))

    expect(buy.update(quantity_input: "5")).to be(false)
    expect(buy.errors.of_kind?(:quantity, :exceeds_position)).to be(true)
    expect(buy.reload.quantity).to eq(10)
  end

  it "no permite borrar una compra de la que depende una venta" do
    buy = record!("buy", "10", "1000")
    record!("sell", "8", "900", date: Date.new(2026, 12, 5))

    expect(buy.destroy).to be(false)
    expect(buy.errors.of_kind?(:base, :position_would_go_negative)).to be(true)
    expect(Trade.exists?(buy.id)).to be(true)
  end

  it "al editarla actualiza su movimiento y al borrarla lo borra (y la posición, si era la última)" do
    trade = record!("buy", "10", "950")
    trade.update!(amount_input: "960", fee_input: "2", date: Date.new(2026, 12, 3))
    expect(Transaction.find(trade.transaction_id)).to have_attributes(amount_cents: -96_200, date: Date.new(2026, 12, 3))

    movement_id = trade.transaction_id
    holding_id = trade.holding_id
    trade.destroy!
    expect(Transaction.exists?(movement_id)).to be(false)
    expect(Holding.exists?(holding_id)).to be(false)
    expect(broker.balance_cents).to eq(200_000)
  end

  it "sin efectivo neto no crea movimiento (importe igual a la comisión)" do
    record!("buy", "10", "1000")
    sell = record!("sell", "1", "1", fee: "1", date: Date.new(2026, 12, 2))

    expect(sell.transaction_id).to be_nil
  end

  it "solo opera en cuentas de inversión abiertas y en la moneda del valor" do
    checking = create(:account, household: household, kind: "checking")
    usd = create(:account, household: household, kind: "investment", currency: "USD")
    closed = create(:account, household: household, kind: "other", status: "closed")

    expect(record("buy", "1", "10", account: checking).tap(&:valid?).errors.of_kind?(:account_id, :not_investment)).to be(true)
    expect(record("buy", "1", "10", account: usd).tap(&:valid?).errors.of_kind?(:account_id, :currency_mismatch)).to be(true)
    expect(record("buy", "1", "10", account: closed).tap(&:valid?).errors.of_kind?(:account_id, :closed)).to be(true)
  end

  it "no usa cuentas ni valores de otro hogar" do
    other = create(:account, kind: "investment")
    trade = record("buy", "1", "10", account: other)

    expect(trade.save).to be(false)
    expect(trade.errors.of_kind?(:account_id, :blank)).to be(true)
  end

  it "valida cantidad, importe y comisión" do
    trade = record("buy", "abc", "", fee: "-1")

    expect(trade).not_to be_valid
    expect(trade.errors.of_kind?(:quantity, :not_a_number)).to be(true)
    expect(trade.errors.of_kind?(:amount, :blank)).to be(true)
  end

  it "interpreta cantidades con coma o punto decimal" do
    expect(described_class.parse_quantity("0,005")).to eq(BigDecimal("0.005"))
    expect(described_class.parse_quantity("0.005")).to eq(BigDecimal("0.005"))
    expect(described_class.parse_quantity("1.234,5")).to eq(BigDecimal("1234.5"))
    expect(described_class.format_quantity(BigDecimal("0.00012345"))).to eq("0,00012345")
    expect(described_class.format_quantity(BigDecimal("10"))).to eq("10")
  end

  it "el valor y la cuenta no se borran ni cambian de moneda con posiciones" do
    record!("buy", "1", "10")

    expect(vwce.destroy).to be(false)
    expect(vwce.reload.update(currency: "USD")).to be(false)
    expect(vwce.errors.of_kind?(:currency, :locked)).to be(true)
  end
end
