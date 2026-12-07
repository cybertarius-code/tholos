require "rails_helper"

# Próximos vencimientos (US-0202): ocurrencias en memoria, sin generar movimientos
RSpec.describe RecurringPayments::Upcoming do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:today) { Date.new(2026, 12, 4) }

  before { travel_to today }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                           frequency: "monthly", starts_on: today + 3 }.merge(attributes))
  end

  def upcoming(days, **options)
    described_class.new(household, to: today + days, **options)
  end

  it "calcula las ocurrencias del rango sin generar movimientos" do
    create_payment(name: "Netflix", starts_on: today + 3)
    create_payment(name: "Seguro coche", starts_on: today + 20, amount_input: "300")

    expect { upcoming(30).items }.not_to change(Transaction, :count)
    expect(upcoming(7).items.map(&:name)).to eq([ "Netflix" ])
    expect(upcoming(30).items.map { |item| [ item.name, item.date, item.days_until ] })
      .to eq([ [ "Netflix", today + 3, 3 ], [ "Seguro coche", today + 20, 20 ] ])
  end

  it "un pago semanal sale cada semana del rango, también cruzando el año" do
    travel_to Date.new(2026, 12, 20)
    create_payment(name: "Clase", frequency: "weekly", starts_on: Date.new(2026, 12, 21))

    dates = described_class.new(household, to: Date.new(2027, 1, 19)).items.map(&:date)
    expect(dates).to eq([ Date.new(2026, 12, 21), Date.new(2026, 12, 28), Date.new(2027, 1, 4),
                          Date.new(2027, 1, 11), Date.new(2027, 1, 18) ])
  end

  it "un pago del día 31 vence el último día de los meses cortos" do
    create_payment(name: "Alquiler", starts_on: Date.new(2026, 12, 31))

    dates = described_class.new(household, from: Date.new(2027, 2, 1), to: Date.new(2027, 3, 31)).items.map(&:date)
    expect(dates).to eq([ Date.new(2027, 2, 28), Date.new(2027, 3, 31) ])
  end

  it "no pasa de ends_on" do
    create_payment(frequency: "weekly", starts_on: today + 1, ends_on: today + 10)

    expect(upcoming(30).items.map(&:date)).to eq([ today + 1, today + 8 ])
  end

  it "deja fuera las ocurrencias de los pagos pausados y cancelados" do
    create_payment(name: "Gimnasio").update_column(:status, "paused")
    create_payment(name: "HBO").update_column(:status, "cancelled")
    create_payment(name: "Netflix")

    expect(upcoming(30).items.map(&:name)).to eq([ "Netflix" ])
  end

  it "incluye los movimientos ya generados una sola vez y con su importe" do
    payment = create_payment(starts_on: today + 2)
    payment.generate_scheduled!
    Transaction.find_by!(recurring_payment_id: payment.id).update!(amount_input: "15", direction: "expense")

    items = upcoming(40).items
    expect(items.map(&:date)).to eq([ today + 2, (today + 2).next_month ])
    expect(items.first).to be_generated
    expect(items.first.amount_cents).to eq(-1_500)
    expect(items.second).not_to be_generated
    expect(items.second.amount_cents).to eq(-1_399)
  end

  it "pone primero los vencidos sin registrar, también los de un pago ya pausado" do
    payment = create_payment(name: "Luz", starts_on: today - 1)
    payment.generate_scheduled!
    payment.update_column(:status, "paused")
    create_payment(name: "Netflix", starts_on: today + 1)

    items = upcoming(7).items
    expect(items.map(&:name)).to eq([ "Luz", "Netflix" ])
    expect(items.first).to be_overdue
    expect(items.first.days_until).to eq(-1)
  end

  it "una transferencia es un solo vencimiento aunque tenga dos lados" do
    payment = create_payment(name: "Ahorro mensual", flow: "transfer", to_account_id: savings.id, amount_input: "300",
                             starts_on: today + 1)
    payment.generate_scheduled!

    expect(upcoming(7).items.sole).to have_attributes(name: "Ahorro mensual", amount_cents: 30_000)
  end

  it "solo se puede registrar la próxima ocurrencia sin movimiento, no las siguientes" do
    create_payment(frequency: "weekly", starts_on: today + 10)

    expect(upcoming(30).items.map(&:payable?)).to eq([ true, false, false ])
  end

  it "suma por moneda lo que sale, lo que entra y lo que va entre cuentas" do
    create_payment(name: "Netflix")
    create_payment(name: "Nómina", flow: "income", amount_input: "2500", starts_on: today + 5)
    create_payment(name: "Ahorro", flow: "transfer", to_account_id: savings.id, amount_input: "300", starts_on: today + 6)

    expect(upcoming(7).totals).to eq("EUR" => { outgoing: -1_399, incoming: 250_000, transfers: 30_000 })
  end
end
