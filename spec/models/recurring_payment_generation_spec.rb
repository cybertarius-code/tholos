require "rails_helper"

# Generación de los movimientos programados (US-0203, PRD-F2 §5 y §7)
RSpec.describe RecurringPayment, "generate_scheduled!" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:visa) { create(:account, :credit_card, household: household, name: "Visa", opening_balance_cents: -5_000) }
  let(:subscriptions) { create(:category, household: household, name: "Suscripciones") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }

  before { travel_to Date.new(2026, 12, 1) }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: visa.id,
                                           category_id: subscriptions.id, amount_input: "13,99",
                                           frequency: "monthly", starts_on: Date.new(2026, 12, 6) }.merge(attributes))
  end

  def generated(payment)
    Transaction.where(recurring_payment_id: payment.id).order(:date)
  end

  it "con 7 días de antelación genera el vencimiento a 5 días como gasto programado y avanza next_due_on" do
    payment = create_payment
    payment.generate_scheduled!

    expect(generated(payment).sole).to have_attributes(account_id: visa.id, amount_cents: -1_399, date: Date.new(2026, 12, 6),
                                                       status: "scheduled", category_id: subscriptions.id, payee: "Netflix")
    expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 6))
  end

  it "baja el saldo proyectado de la cuenta y no el actual" do
    payment = create_payment
    expect { payment.generate_scheduled! }.to change(visa, :projected_balance_cents).by(-1_399)
    expect(visa.balance_cents(on: Date.new(2026, 12, 31))).to eq(-5_000)
  end

  it "no genera lo que queda más allá de la antelación" do
    payment = create_payment(starts_on: Date.new(2026, 12, 9))
    payment.generate_scheduled!

    expect(generated(payment)).to be_empty
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 9))
  end

  it "usa la antelación del hogar" do
    household.update!(recurring_lead_days: 10)
    payment = create_payment(starts_on: Date.new(2026, 12, 9))
    payment.generate_scheduled!

    expect(generated(payment).pluck(:date)).to eq([ Date.new(2026, 12, 9) ])
  end

  it "genera el ingreso en positivo" do
    payment = create_payment(name: "Nómina", flow: "income", account_id: checking.id, category_id: salary.id,
                             amount_input: "2.500", starts_on: Date.new(2026, 12, 1))
    payment.generate_scheduled!

    expect(generated(payment).sole).to have_attributes(amount_cents: 250_000, category_id: salary.id, status: "scheduled")
  end

  it "genera la transferencia con sus dos lados programados, sin categoría y fuera de ingresos y gastos" do
    payment = create_payment(name: "Ahorro mensual", flow: "transfer", account_id: checking.id, to_account_id: savings.id,
                             category_id: nil, amount_input: "300", starts_on: Date.new(2026, 12, 5))
    payment.generate_scheduled!

    outflow = generated(payment).sole
    transfer = Transfer.includes(:legs).find(outflow.transfer_id)
    expect(outflow).to have_attributes(account_id: checking.id, amount_cents: -30_000, status: "scheduled", category_id: nil)
    expect(transfer.inflow).to have_attributes(account_id: savings.id, amount_cents: 30_000, status: "scheduled",
                                               recurring_payment_id: nil)
    expect(Transaction.income_and_expense).to be_empty
    expect(checking.balance_cents(on: Date.new(2026, 12, 31))).to eq(100_000)
    expect(checking.projected_balance_cents).to eq(70_000)
  end

  it "ejecutado dos veces el mismo día no duplica" do
    payment = create_payment
    payment.generate_scheduled!
    payment.generate_scheduled!

    expect(generated(payment).count).to eq(1)
  end

  it "si otro proceso ya generó la fecha (índice único), la da por hecha y sigue" do
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 12, 1))
    create(:transaction, :scheduled, account: visa, amount_cents: -1_399, date: Date.new(2026, 12, 1),
                                     recurring_payment_id: payment.id)

    payment.generate_scheduled!

    expect(generated(payment).pluck(:date)).to eq([ Date.new(2026, 12, 1), Date.new(2026, 12, 8) ])
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 15))
  end

  it "con el servidor parado 3 días genera las ocurrencias atrasadas sin saltarse ninguna" do
    household.update!(recurring_lead_days: 0)
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 11, 21))
    travel_to Date.new(2026, 11, 20)
    payment.generate_scheduled!
    expect(generated(payment)).to be_empty

    # Último día parado: el 28/11. El 29 recupera el 21 y el 28
    travel_to Date.new(2026, 11, 29)
    payment.reload.generate_scheduled!
    expect(generated(payment).pluck(:date)).to eq([ Date.new(2026, 11, 21), Date.new(2026, 11, 28) ])
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 5))
  end

  it "salta las ocurrencias de hace más de 31 días (alta con inicio en el pasado)" do
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 9, 1))
    payment.generate_scheduled!

    expect(generated(payment).pluck(:date).first).to eq(Date.new(2026, 11, 3))
    expect(generated(payment).pluck(:date).last).to eq(Date.new(2026, 12, 8))
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 15))
  end

  it "no genera nada tras ends_on y deja next_due_on después del fin" do
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 11, 24), ends_on: Date.new(2026, 12, 1))
    payment.generate_scheduled!
    payment.reload.generate_scheduled!

    expect(generated(payment).pluck(:date)).to eq([ Date.new(2026, 11, 24), Date.new(2026, 12, 1) ])
    expect(payment.next_due_on).to eq(Date.new(2026, 12, 8))
  end

  it "no genera nada con ends_on pasado" do
    payment = create_payment(starts_on: Date.new(2026, 10, 6), ends_on: Date.new(2026, 10, 31))
    payment.update_column(:next_due_on, Date.new(2026, 11, 6))
    payment.generate_scheduled!

    expect(generated(payment)).to be_empty
  end

  it "no genera nada si está pausado o cancelado" do
    paused = create_payment(status: "paused")
    cancelled = create_payment(name: "HBO", status: "cancelled")
    paused.generate_scheduled!
    cancelled.generate_scheduled!

    expect(Transaction.count).to eq(0)
  end

  it "con la cuenta cerrada informa del error y no avanza next_due_on" do
    payment = create_payment(account_id: checking.id)
    checking.update_column(:status, "closed")

    expect(Rails.error).to receive(:report).with(instance_of(ActiveRecord::RecordInvalid), hash_including(handled: true))
    payment.reload.generate_scheduled!

    expect(generated(payment)).to be_empty
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 6))
  end
end
