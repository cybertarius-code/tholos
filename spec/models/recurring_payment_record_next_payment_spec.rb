require "rails_helper"

# "Generar y registrar" desde la tarjeta de vencimientos (US-0202)
RSpec.describe RecurringPayment, "record_next_payment" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }

  before { travel_to Date.new(2026, 12, 4) }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Seguro", flow: "expense", account_id: checking.id, amount_input: "300",
                                           frequency: "monthly", starts_on: Date.new(2026, 12, 20) }.merge(attributes))
  end

  it "genera la ocurrencia de next_due_on, la concilia con el importe real y avanza next_due_on" do
    payment = create_payment

    movement = payment.record_next_payment(amount_input: "310,50", date: "2026-12-04")

    expect(movement.errors).to be_empty
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: -31_050, date: Date.new(2026, 12, 4),
                                               recurring_payment_id: payment.id)
    expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 20))
    expect(payment.amount_cents).to eq(30_000)
  end

  it "el job no vuelve a generar la ocurrencia registrada" do
    payment = create_payment
    payment.record_next_payment(amount_input: "300", date: "2026-12-04")

    payment.reload.generate_scheduled!(through: Date.new(2026, 12, 31))
    expect(Transaction.where(recurring_payment_id: payment.id).count).to eq(1)
  end

  it "en una transferencia concilia los dos lados" do
    payment = create_payment(flow: "transfer", to_account_id: savings.id)

    movement = payment.record_next_payment(amount_input: "300", date: "2026-12-04")
    expect(Transaction.where(transfer_id: movement.transfer_id).pluck(:status)).to eq(%w[ cleared cleared ])
    expect(savings.balance_cents).to eq(30_000)
  end

  it "con un importe no válido no deja nada y next_due_on no cambia" do
    payment = create_payment

    movement = payment.record_next_payment(amount_input: "abc", date: "2026-12-04")

    expect(movement.errors[:amount]).to be_present
    expect(Transaction.where(recurring_payment_id: payment.id)).to be_empty
    expect(payment.next_due_on).to eq(Date.new(2026, 12, 20))
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 20))
  end

  it "no registra un pago pausado ni pasado su fin" do
    paused = create_payment.tap { |payment| payment.update_column(:status, "paused") }
    ended = create_payment(starts_on: Date.new(2026, 11, 20), ends_on: Date.new(2026, 11, 30))
    ended.update_column(:next_due_on, Date.new(2026, 12, 20))

    expect { paused.record_next_payment(amount_input: "1", date: "2026-12-04") }.to raise_error(ActiveRecord::RecordNotFound)
    expect { ended.record_next_payment(amount_input: "1", date: "2026-12-04") }.to raise_error(ActiveRecord::RecordNotFound)
  end
end
