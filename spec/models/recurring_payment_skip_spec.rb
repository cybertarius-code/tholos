require "rails_helper"

# Saltar una ocurrencia (US-0205)
RSpec.describe RecurringPayment, "skip!" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }

  before { travel_to Date.new(2026, 12, 20) }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "40",
                                           frequency: "monthly", starts_on: Date.new(2027, 1, 1) }.merge(attributes))
  end

  def movements(payment)
    Transaction.where(recurring_payment_id: payment.id)
  end

  it "antes de generar: no se genera ese día y el próximo vencimiento pasa al mes siguiente" do
    payment = create_payment
    payment.skip!(Date.new(2027, 1, 1))

    expect(payment.reload.next_due_on).to eq(Date.new(2027, 2, 1))
    travel_to Date.new(2027, 1, 30)
    payment.reload.generate_scheduled!
    expect(movements(payment).pluck(:date)).to eq([ Date.new(2027, 2, 1) ])
  end

  it "ya generada: borra el programado y recupera el saldo proyectado" do
    payment = create_payment(starts_on: Date.new(2026, 12, 24))
    payment.generate_scheduled!

    expect { payment.skip!(Date.new(2026, 12, 24)) }.to change(checking, :projected_balance_cents).by(4_000)
    expect(movements(payment)).to be_empty
  end

  it "el job no recrea una ocurrencia saltada aunque next_due_on vuelva atrás" do
    payment = create_payment(starts_on: Date.new(2026, 12, 24))
    payment.generate_scheduled!
    payment.skip!(Date.new(2026, 12, 24))
    payment.update_column(:next_due_on, Date.new(2026, 12, 24))

    payment.reload.generate_scheduled!
    expect(movements(payment)).to be_empty
    expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 24))
  end

  it "una ocurrencia futura saltada no corre next_due_on y el job la salta al llegar" do
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 12, 21))
    payment.skip!(Date.new(2026, 12, 28))
    expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 21))

    payment.generate_scheduled!(through: Date.new(2027, 1, 5))
    expect(movements(payment).pluck(:date)).to contain_exactly(Date.new(2026, 12, 21), Date.new(2027, 1, 4))
  end

  it "en una transferencia borra los dos lados" do
    payment = create_payment(flow: "transfer", to_account_id: savings.id, amount_input: "300", starts_on: Date.new(2026, 12, 24))
    payment.generate_scheduled!

    expect { payment.skip!(Date.new(2026, 12, 24)) }.to change(Transfer, :count).by(-1)
    expect(savings.projected_balance_cents).to eq(0)
  end

  it "no se puede saltar una ocurrencia registrada ni un día que no es ocurrencia" do
    payment = create_payment(starts_on: Date.new(2026, 12, 24))
    payment.generate_scheduled!
    movements(payment).sole.record_payment(amount_input: "40", date: "2026-12-24")

    expect(payment.skippable?(Date.new(2026, 12, 24))).to be(false)
    expect(payment.skippable?(Date.new(2027, 1, 10))).to be(false)
    expect { payment.skip!(Date.new(2026, 12, 24)) }.to raise_error(ArgumentError)
  end

  it "los vencimientos no muestran la ocurrencia saltada" do
    payment = create_payment(frequency: "weekly", starts_on: Date.new(2026, 12, 21))
    payment.skip!(Date.new(2026, 12, 28))

    dates = RecurringPayments::Upcoming.new(household, to: Date.new(2027, 1, 10)).items.map(&:date)
    expect(dates).to eq([ Date.new(2026, 12, 21), Date.new(2027, 1, 4) ])
  end

  it "se borra con el pago" do
    payment = create_payment
    payment.skip!(Date.new(2027, 1, 1))

    expect { payment.destroy! }.to change(RecurringPaymentSkip, :count).by(-1)
  end
end
