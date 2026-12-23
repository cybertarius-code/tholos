require "rails_helper"

# Cálculo del patrimonio (US-0507, PRD-F5 §5)
RSpec.describe NetWorth do
  let(:household) { create(:household) }
  let(:today) { Date.new(2026, 12, 22) }
  let(:broker) { account("Broker", "investment", 100_000) }

  def account(name, kind, cents, **attributes)
    create(:account, household: household, name: name, kind: kind, opening_balance_cents: cents, **attributes)
  end

  def buy!(security, quantity, amount, date: Date.new(2026, 12, 1), account: broker, kind: "buy")
    Trade.create!(household: household, account_id: account.id, security_id: security.id, kind: kind, date: date,
                  quantity_input: quantity, amount_input: amount)
  end

  def calculate(on: today)
    described_class.calculate(household, on: on)
  end

  it "suma las cuatro clases con su signo" do
    account("Corriente", "checking", 500_000)
    account("Prestado a Ana", "other", 10_000)
    account("Visa", "credit_card", -45_000)
    account("Hipoteca", "loan", -9_000_000)
    create(:asset, household: household, category: "property", purchase_price_cents: 20_000_000)
    security = create(:security, household: household)
    buy!(security, "10", "950")
    create(:price, security: security, date: Date.new(2026, 12, 1), price_cents: 10_100)

    result = calculate
    # Inversiones: 1.000 € de efectivo − 950 € de la compra + 1.010 € de la posición
    expect(result.totals).to eq("cash" => 510_000, "investments" => 106_000, "assets" => 20_000_000, "liabilities" => -9_045_000)
    expect(result.net_worth_cents).to eq(11_571_000)
    expect(result.excluded).to be_empty
  end

  it "bien con préstamo: la deuda se resta una sola vez" do
    account("Efectivo", "cash", 0)
    before = calculate.net_worth_cents
    loan = account("Préstamo coche", "loan", -800_000)
    create(:asset, household: household, purchase_price_cents: 1_200_000, loan_account_id: loan.id)

    result = calculate
    expect(result.totals).to include("assets" => 1_200_000, "liabilities" => -800_000)
    expect(result.net_worth_cents - before).to eq(400_000)
  end

  it "préstamo cancelado: solo cuenta el bien" do
    loan = account("Préstamo coche", "loan", -800_000)
    create(:asset, household: household, purchase_price_cents: 1_200_000, loan_account_id: loan.id)
    loan.adjust_balance!(to_cents: 0, on: today)

    expect(calculate.net_worth_cents).to eq(1_200_000)
  end

  it "deja fuera las cuentas excluidas, las cerradas y lo que no tiene tipo de cambio; lista las excluidas y lo que no tiene tipo" do
    account("Corriente", "checking", 100_000)
    account("Comunes", "checking", 50_000, include_in_net_worth: false)
    account("Vieja", "checking", 70_000, status: "closed")
    account("Dólares", "checking", 200_000, currency: "USD")
    create(:asset, household: household, name: "Condo", currency: "USD", purchase_price_cents: 5_000_000)

    result = calculate
    expect(result.net_worth_cents).to eq(100_000)
    expect(result.excluded.map { |line| [ line.label, line.exclusion, line.amount_cents, line.currency ] }).to contain_exactly(
      [ "Comunes", :setting, 50_000, "EUR" ], [ "Dólares", :currency, 200_000, "USD" ], [ "Condo", :currency, 5_000_000, "USD" ]
    )
  end

  describe "en otras monedas (US-0613)" do
    before do
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 27), rate: "1.2500")
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 12, 21), rate: "1.0000")
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 12, 23), rate: "4.0000") # mañana
    end

    it "convierte cuentas, préstamos, posiciones y bienes con el último tipo hasta la fecha" do
      account("Dólares", "checking", 100_000, currency: "USD")
      account("Préstamo", "loan", -50_000, currency: "USD")
      broker = account("Broker USD", "investment", 95_000, currency: "USD")
      security = create(:security, household: household, currency: "USD")
      buy!(security, "10", "950", date: Date.new(2026, 11, 20), account: broker)
      create(:price, security: security, date: Date.new(2026, 11, 20), price_cents: 10_000)
      create(:asset, household: household, name: "Condo", currency: "USD", purchase_price_cents: 5_000_000)

      expect(calculate.totals).to eq("cash" => 100_000, "investments" => 100_000, "assets" => 5_000_000, "liabilities" => -50_000)

      # El 30/11, un lunes, vale el tipo del viernes 27: 1,25
      november = calculate(on: Date.new(2026, 11, 30))
      expect(november.totals).to eq("cash" => 80_000, "investments" => 80_000, "assets" => 4_000_000, "liabilities" => -40_000)
      expect(november.excluded).to be_empty
      expect(november.lines_for("cash").sole)
        .to have_attributes(amount_cents: 80_000, currency: "EUR", original_cents: 100_000, original_currency: "USD", converted?: true)
    end

    it "lo marcado para no contar sigue fuera, en su moneda" do
      account("Dólares", "checking", 100_000, currency: "USD", include_in_net_worth: false)

      expect(calculate.excluded.sole).to have_attributes(exclusion: :setting, amount_cents: 100_000, currency: "USD", converted?: false)
    end

    it "lo que no tiene tipo sigue apartado, sin contar como cero" do
      account("Dólares", "checking", 100_000, currency: "USD")
      create(:asset, household: household, name: "Cottage", currency: "GBP", purchase_price_cents: 5_000_000)

      expect(calculate.net_worth_cents).to eq(100_000)
      expect(calculate.excluded.sole).to have_attributes(label: "Cottage", exclusion: :currency, amount_cents: 5_000_000, currency: "GBP")
    end

    it "consulta los tipos una sola vez, y ninguna si todo está en euros" do
      queries = 0
      counter = ->(*, payload) { queries += 1 if payload[:sql].include?("exchange_rates") && payload[:name] != "SCHEMA" }
      count = -> { queries = 0; ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { calculate }; queries }

      account("Corriente", "checking", 100_000)
      expect(count.call).to eq(0)
      3.times { |index| account("Dólares #{index}", "checking", 100_000, currency: "USD") }
      expect(count.call).to eq(1)
    end
  end

  it "una posición sin precio y un bien sin valor cuentan 0, con aviso" do
    buy!(create(:security, household: household, name: "Bitcoin", symbol: "BTC"), "0,5", "300")
    create(:asset, household: household, name: "Anillo", purchase_price_cents: nil)

    result = calculate
    expect(result.net_worth_cents).to eq(70_000)
    expect(result.unvalued.map(&:label)).to eq([ "Bitcoin (BTC) · Broker", "Anillo" ])
  end

  it "una posición cerrada no sale" do
    security = create(:security, household: household)
    buy!(security, "10", "100")
    buy!(security, "10", "150", kind: "sell", date: Date.new(2026, 12, 2))

    expect(calculate.lines.map(&:item)).to eq([ broker ])
  end

  it "en una fecha pasada solo cuenta lo que había ese día" do
    checking = account("Corriente", "checking", 100_000)
    create(:transaction, account: checking, amount_cents: -30_000, date: Date.new(2026, 12, 5))
    create(:transaction, account: checking, amount_cents: -1_000, date: Date.new(2026, 11, 5), status: "pending")
    account("Nueva", "savings", 999_999, opening_date: Date.new(2026, 12, 10))
    security = create(:security, household: household)
    buy!(security, "10", "500", date: Date.new(2026, 11, 10))
    buy!(security, "10", "600", date: Date.new(2026, 12, 3), kind: "sell")
    create(:price, security: security, date: Date.new(2026, 11, 20), price_cents: 5_500)
    create(:price, security: security, date: Date.new(2026, 12, 3), price_cents: 6_000)
    flat = create(:asset, household: household, purchase_price_cents: 1_000_000, purchased_on: Date.new(2026, 1, 1))
    create(:valuation, asset: flat, date: Date.new(2026, 12, 15), value_cents: 2_000_000)
    create(:asset, household: household, purchase_price_cents: 7_777, purchased_on: Date.new(2026, 12, 20))

    november = calculate(on: Date.new(2026, 11, 30))
    expect(november.totals).to eq("cash" => 100_000, "investments" => 50_000 + 55_000, "assets" => 1_000_000, "liabilities" => 0)
    expect(calculate.totals).to eq("cash" => 1_069_999, "investments" => 110_000, "assets" => 2_007_777, "liabilities" => 0)
  end

  it "un bien o una posición excluidos no cuentan y vuelven a contar al reactivarlos (US-0510)" do
    security = create(:security, household: household, name: "Fondo")
    buy!(security, "10", "950")
    create(:price, security: security, date: Date.new(2026, 12, 1), price_cents: 10_000)
    flat = create(:asset, household: household, name: "Piso", purchase_price_cents: 500_000)
    holding = Holding.find_by!(security_id: security.id)
    [ flat, holding ].each { |item| item.update!(include_in_net_worth: false) }

    # Solo queda el efectivo del bróker: 1.000 € − 950 €
    result = calculate
    expect(result.net_worth_cents).to eq(5_000)
    expect(result.excluded.map { |line| [ line.label, line.exclusion, line.amount_cents ] })
      .to eq([ [ "Fondo · Broker", :setting, 100_000 ], [ "Piso", :setting, 500_000 ] ])

    [ flat, holding ].each { |item| item.update!(include_in_net_worth: true) }
    expect(calculate).to have_attributes(net_worth_cents: 605_000, excluded: [])
  end

  it "no mezcla hogares" do
    create(:account, opening_balance_cents: 1_000)
    create(:asset)

    expect(calculate).to be_empty
  end
end
