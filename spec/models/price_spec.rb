require "rails_helper"

# Precios manuales (US-0504)
RSpec.describe Price do
  let(:security) { create(:security) }

  it "guarda el precio del formulario con coma decimal y redondea al céntimo" do
    price = security.prices.create!(date: Date.new(2026, 12, 1), price_input: "101,256")

    expect(price.price_cents).to eq(10_126)
    expect(price.source).to eq("manual")
  end

  it "uno por valor y día" do
    create(:price, security: security, date: Date.new(2026, 12, 1))
    duplicate = security.prices.new(date: Date.new(2026, 12, 1), price_input: "99")

    expect(duplicate.save).to be(false)
    expect(duplicate.errors.of_kind?(:date, :taken)).to be(true)
  end

  it "valida el precio" do
    expect(security.prices.new(date: Date.current, price_input: "abc").tap(&:valid?).errors.of_kind?(:price, :not_a_number)).to be(true)
    expect(security.prices.new(date: Date.current, price_input: "").tap(&:valid?).errors.of_kind?(:price, :blank)).to be(true)
  end

  it "el último precio conocido de cada valor hasta una fecha, en una consulta" do
    other = create(:security, household: security.household)
    create(:price, security: security, date: Date.new(2026, 11, 1), price_cents: 9_000)
    create(:price, security: security, date: Date.new(2026, 12, 1), price_cents: 10_000)
    create(:price, security: security, date: Date.new(2026, 12, 20), price_cents: 11_000)
    create(:price, security: other, date: Date.new(2026, 10, 1), price_cents: 500)

    queries = 0
    count = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
    latest = ActiveSupport::Notifications.subscribed(count, "sql.active_record") do
      described_class.latest_for([ security.id, other.id ], on: Date.new(2026, 12, 10))
    end
    expect(queries).to eq(1)
    expect(latest.transform_values(&:price_cents)).to eq(security.id => 10_000, other.id => 500)
  end

  it "un valor con precios no se borra" do
    create(:price, security: security)

    expect(security.destroy).to be(false)
  end
end
