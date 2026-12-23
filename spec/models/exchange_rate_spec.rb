require "rails_helper"

# Conversión a euros (US-0606, ADR-0021)
RSpec.describe ExchangeRate do
  let(:friday) { Date.new(2027, 1, 15) }

  # La misma conversión por SQL, con un movimiento real
  def sql_convert(cents, currency:, date:, base: "EUR")
    account = create(:account, currency: currency, opening_date: Date.new(2020, 1, 1))
    movement = create(:transaction, account: account, amount_cents: cents, date: date)
    Transaction.where(id: movement.id).joins(described_class.join_sql).pick(Arel.sql(described_class.base_cents_sql(base)))
  end

  def expect_both(cents, currency: "USD", date: friday, to_eq:)
    expect(described_class.convert(cents, from: currency, on: date)).to eq(to_eq)
    expect(sql_convert(cents, currency: currency, date: date)).to eq(to_eq)
  end

  it "usa el tipo del día: 2.000 USD a 1,0690 son 1.870,91 €" do
    create(:exchange_rate, date: friday - 1, rate: "1.2")
    create(:exchange_rate, date: friday, rate: "1.0690")
    create(:exchange_rate, date: friday + 3, rate: "1.3")

    expect_both(200_000, to_eq: 187_091)
    expect_both(-200_000, to_eq: -187_091)
  end

  it "en fin de semana vale el del viernes" do
    create(:exchange_rate, date: friday)

    expect_both(200_000, date: friday + 2, to_eq: 187_091)
  end

  it "sin tipo anterior no convierte; el euro no necesita tipo" do
    create(:exchange_rate, date: friday)

    expect_both(100, date: friday - 1, to_eq: nil)
    expect_both(100, currency: "GBP", to_eq: nil)
    expect_both(100, currency: "EUR", date: friday - 1, to_eq: 100)
  end

  it "redondea el medio céntimo hacia arriba, también en negativo" do
    create(:exchange_rate, date: friday, rate: "2")

    { 1 => 1, 3 => 2, 5 => 3, -1 => -1, -3 => -2 }.each { |cents, expected| expect_both(cents, to_eq: expected) }
  end

  it "una moneda sin dos decimales queda sin convertir aunque tenga tipo" do
    create(:exchange_rate, currency: "JPY", date: friday, rate: "172.84")

    expect_both(1_000, currency: "JPY", to_eq: nil)
  end

  it "con otra moneda base solo cuenta lo que ya está en ella" do
    create(:exchange_rate, date: friday)

    expect(described_class.convert(100, from: "EUR", on: friday, to: "USD")).to be_nil
    expect(described_class.convert(100, from: "USD", on: friday, to: "USD")).to eq(100)
    expect(sql_convert(100, currency: "EUR", date: friday, base: "USD")).to be_nil
    expect(sql_convert(100, currency: "USD", date: friday, base: "USD")).to eq(100)
  end

  it "Ruby y SQL dan lo mismo con importes y tipos al azar" do
    rng = Random.new(RSpec.configuration.seed)
    account = create(:account, currency: "USD", opening_date: Date.new(2020, 1, 1))
    movements = Array.new(60) do |index|
      date = friday + index
      create(:exchange_rate, date: date, rate: (BigDecimal(rng.rand(1..3_000_000_000)) / 100_000_000).to_s)
      create(:transaction, account: account, date: date, amount_cents: [ -1, 1 ].sample(random: rng) * rng.rand(1..10_000_000))
    end

    by_sql = Transaction.joins(described_class.join_sql).pluck(:id, Arel.sql(described_class.base_cents_sql("EUR"))).to_h
    by_ruby = movements.to_h { |movement| [ movement.id, described_class.convert(movement.amount_cents, from: "USD", on: movement.date) ] }
    expect(by_sql).to eq(by_ruby)
  end

  it "en lote: una consulta para todas las monedas de una fecha" do
    create(:exchange_rate, date: friday - 1, rate: "1.2")
    create(:exchange_rate, date: friday, rate: "2")
    create(:exchange_rate, currency: "GBP", date: friday - 30, rate: "0.5")

    converter = described_class.converter(%w[ EUR USD GBP CHF USD ], on: friday)
    expect(%w[ EUR USD GBP CHF ].map { |code| converter.convert(100, from: code) }).to eq([ 100, 50, 200, nil ])
    expect(converter.convertible?("CHF")).to be(false)
  end

  it "la BD no admite dos tipos del mismo día ni un tipo de cero" do
    create(:exchange_rate)

    expect { create(:exchange_rate) }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { build(:exchange_rate, currency: "GBP", rate: 0).save(validate: false) }.to raise_error(ActiveRecord::StatementInvalid, /rate_positivo/)
  end
end
