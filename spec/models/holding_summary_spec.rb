require "rails_helper"

# Posiciones con su precio actual (US-0503)
RSpec.describe Holding::Summary do
  let(:household) { create(:household) }
  let(:broker) { create(:account, household: household, kind: "investment") }

  def trade!(security, kind, quantity, amount, date: Date.new(2026, 12, 1), account: broker)
    Trade.create!(household: household, account_id: account.id, security_id: security.id, kind: kind, date: date,
                  quantity_input: quantity, amount_input: amount)
  end

  it "10 acciones a 95 € con precio 101 €: valor 1.010 €, G/P +60 € y ROI +6,3 %" do
    security = create(:security, household: household)
    trade!(security, "buy", "10", "950")
    create(:price, security: security, date: Date.new(2026, 12, 1), price_cents: 10_100)

    summary = described_class.for_household(household, on: Date.new(2026, 12, 10)).sole
    expect(summary).to have_attributes(quantity: 10, cost_cents: 95_000, average_cost_cents: 9_500,
                                       market_value_cents: 101_000, gain_cents: 6_000)
    expect(summary.roi.round(3)).to eq(BigDecimal("0.063"))
  end

  it "coste medio tras compra y venta, con el último precio conocido hasta la fecha" do
    security = create(:security, household: household)
    trade!(security, "buy", "10", "1000", date: Date.new(2026, 11, 1))
    trade!(security, "buy", "10", "1200", date: Date.new(2026, 11, 2))
    trade!(security, "sell", "5", "600", date: Date.new(2026, 11, 3))
    create(:price, security: security, date: Date.new(2026, 11, 20), price_cents: 12_000)
    create(:price, security: security, date: Date.new(2026, 12, 20), price_cents: 99_999)

    summary = described_class.for_household(household, on: Date.new(2026, 12, 10)).sole
    expect(summary).to have_attributes(quantity: 15, cost_cents: 165_000, average_cost_cents: 11_000,
                                       market_value_cents: 180_000, gain_cents: 15_000, realized_gain_cents: 5_000)
    expect(summary.price.date).to eq(Date.new(2026, 11, 20))
  end

  it "sin ningún precio, sin valor ni G/P; los totales lo cuentan aparte, por moneda" do
    priced = create(:security, household: household, name: "A")
    unpriced = create(:security, household: household, name: "B")
    usd_security = create(:security, household: household, name: "C", currency: "USD")
    usd = create(:account, household: household, kind: "investment", currency: "USD")
    trade!(priced, "buy", "1", "100")
    trade!(unpriced, "buy", "1", "50")
    trade!(usd_security, "buy", "2", "30", account: usd)
    create(:price, security: priced, date: Date.new(2026, 12, 1), price_cents: 11_000)

    summaries = described_class.for_household(household, on: Date.new(2026, 12, 10))
    expect(summaries.find { |summary| summary.security == unpriced }).to have_attributes(priced?: false, market_value_cents: nil, gain_cents: nil, roi: nil)

    eur, dollars = described_class.totals(summaries)
    expect(eur).to have_attributes(currency: "EUR", cost_cents: 15_000, value_cents: 11_000, gain_cents: 1_000, unpriced: 1)
    expect(eur.roi).to eq(BigDecimal("0.1"))
    expect(dollars).to have_attributes(currency: "USD", cost_cents: 3_000, value_cents: 0, unpriced: 1)
    expect(dollars.roi).to be_nil
  end
end
