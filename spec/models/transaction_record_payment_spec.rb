require "rails_helper"

# Registrar un pago programado (US-0204)
RSpec.describe Transaction, "#record_payment" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:visa) { create(:account, :credit_card, household: household, name: "Visa", opening_balance_cents: -45_000) }
  let(:subscriptions) { create(:category, household: household, name: "Suscripciones") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:date) { Date.new(2026, 12, 5) }

  before { travel_to Date.new(2026, 12, 6) }

  def generate(**attributes)
    payment = household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: visa.id,
                                                     category_id: subscriptions.id, amount_input: "13,99",
                                                     frequency: "monthly", starts_on: date }.merge(attributes))
    payment.generate_scheduled!
    movement = Transaction.find_by!(recurring_payment_id: payment.id, date: date)
    [ payment, movement ]
  end

  it "con el importe previsto pasa a conciliado y el saldo actual baja 13,99 €" do
    _payment, movement = generate

    expect { expect(movement.record_payment(amount_input: "13,99", date: "2026-12-05")).to be(true) }
      .to change { visa.balance_cents }.by(-1_399)
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: -1_399, date: date)
  end

  it "un gasto con importe y fecha reales distintos conserva el signo y el estimado del recurrente" do
    payment, movement = generate

    expect(movement.record_payment(amount_input: "14,49", date: "2026-12-06")).to be(true)
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: -1_449, date: Date.new(2026, 12, 6))
    expect(payment.reload.amount_cents).to eq(1_399)
  end

  it "un ingreso con importe corregido queda en positivo" do
    _payment, movement = generate(name: "Nómina", flow: "income", account_id: checking.id, category_id: salary.id,
                                  amount_input: "2.500")

    expect(movement.record_payment(amount_input: "2.512,30", date: "2026-12-05")).to be(true)
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: 251_230)
  end

  it "una transferencia de importe estimado pasa a 512,30 € y conciliada en sus dos lados" do
    payment, outflow = generate(name: "Pago Visa", flow: "transfer", account_id: checking.id, to_account_id: visa.id,
                                category_id: nil, amount_input: "450")
    inflow = Transaction.find_by!(transfer_id: outflow.transfer_id, account_id: visa.id)

    # Desde el lado de entrada: registra la transferencia entera
    expect(inflow.record_payment(amount_input: "512,30", date: "2026-12-05")).to be(true)

    expect(outflow.reload).to have_attributes(status: "cleared", amount_cents: -51_230, recurring_payment_id: payment.id)
    expect(inflow.reload).to have_attributes(status: "cleared", amount_cents: 51_230)
    expect(visa.balance_cents).to eq(-45_000 + 51_230)
    expect(checking.balance_cents).to eq(100_000 - 51_230)
    expect(payment.reload.amount_cents).to eq(45_000)
  end

  it "un segundo registro (doble clic) no hace nada" do
    _payment, movement = generate
    movement.record_payment(amount_input: "13,99", date: "2026-12-05")

    expect(Transaction.find(movement.id).record_payment(amount_input: "99", date: "2026-12-06")).to be(true)
    expect(movement.reload).to have_attributes(amount_cents: -1_399, date: date)
  end

  it "con un importe inválido no guarda y explica el error" do
    _payment, movement = generate

    expect(movement.record_payment(amount_input: "abc", date: "2026-12-05")).to be(false)
    expect(movement.errors[:amount]).to be_present
    expect(movement.reload).to be_scheduled
  end

  it "en una transferencia, un importe vacío no guarda ninguno de los dos lados" do
    _payment, outflow = generate(name: "Pago Visa", flow: "transfer", account_id: checking.id, to_account_id: visa.id,
                                 category_id: nil, amount_input: "450")

    expect(outflow.record_payment(amount_input: "", date: "2026-12-05")).to be(false)
    expect(outflow.errors[:amount]).to be_present
    expect(Transaction.where(transfer_id: outflow.transfer_id).pluck(:status)).to eq(%w[ scheduled scheduled ])
  end

  it "no admite la fecha de otra ocurrencia del mismo pago" do
    _payment, movement = generate(frequency: "weekly")

    expect(movement.record_payment(amount_input: "13,99", date: "2026-12-12")).to be(false)
    expect(movement.errors[:date]).to include(I18n.t("activerecord.errors.models.transaction.attributes.date.occurrence_taken"))
    expect(movement.reload).to be_scheduled
  end
end
