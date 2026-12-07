require "rails_helper"

# Pausar, reanudar y cancelar (US-0207)
RSpec.describe RecurringPayment, "estados" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }

  before { travel_to Date.new(2026, 12, 1) }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "40",
                                           frequency: "monthly", starts_on: Date.new(2026, 12, 5) }.merge(attributes))
  end

  def movements(payment)
    Transaction.where(recurring_payment_id: payment.id)
  end

  it "pausado, el job deja de generar sus movimientos" do
    payment = create_payment
    payment.stop!("paused", drop_scheduled: false)

    travel_to Date.new(2027, 1, 1)
    RecurringPayments::GenerateJob.perform_now
    expect(movements(payment)).to be_empty
    expect(payment.reload).to be_paused
  end

  it "al reanudar vence en la primera ocurrencia desde hoy, sin generar los meses pausados" do
    payment = create_payment
    payment.stop!("paused", drop_scheduled: false)

    travel_to Date.new(2027, 3, 15)
    payment.reload.resume!

    expect(payment.reload).to be_active
    expect(movements(payment).pluck(:date)).to be_empty
    expect(payment.next_due_on).to eq(Date.new(2027, 4, 5))
  end

  it "al reanudar el mismo día del vencimiento, ese día cuenta" do
    payment = create_payment
    payment.stop!("paused", drop_scheduled: false)

    travel_to Date.new(2027, 2, 5)
    payment.reload.resume!
    expect(movements(payment).pluck(:date)).to eq([ Date.new(2027, 2, 5) ])
  end

  it "cancelado conserva los movimientos ya pagados" do
    payment = create_payment(starts_on: Date.new(2026, 12, 2))
    payment.generate_scheduled!
    movements(payment).sole.record_payment(amount_input: "40", date: "2026-12-02")

    payment.stop!("cancelled", drop_scheduled: true)
    expect(payment.reload).to be_cancelled
    expect(movements(payment).pluck(:status)).to eq(%w[ cleared ])
  end

  it "puede borrar o dejar los programados pendientes, también los dos lados de una transferencia" do
    kept = create_payment(name: "Luz")
    kept.generate_scheduled!
    dropped = create_payment(name: "Ahorro mensual", flow: "transfer", to_account_id: savings.id, amount_input: "300")
    dropped.generate_scheduled!

    kept.stop!("paused", drop_scheduled: false)
    expect { dropped.stop!("paused", drop_scheduled: true) }.to change(Transfer, :count).by(-1)
    expect(movements(kept).pluck(:status)).to eq(%w[ scheduled ])
    expect(movements(dropped)).to be_empty
    expect(savings.projected_balance_cents).to eq(0)
  end

  it "no se borra un pago con movimientos" do
    payment = create_payment(starts_on: Date.new(2026, 12, 2))
    payment.generate_scheduled!

    expect(payment.destroy).to be(false)
    expect(payment.errors[:base]).to be_present
    expect(described_class.exists?(payment.id)).to be(true)
  end

  it "sin movimientos sí se borra" do
    payment = create_payment(starts_on: Date.new(2027, 1, 2))
    expect(payment.destroy).to be_truthy
  end
end
