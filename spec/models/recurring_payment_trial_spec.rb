require "rails_helper"

# Periodo de prueba con aviso (US-0208)
RSpec.describe RecurringPayment, "periodo de prueba" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }

  before { travel_to Date.new(2026, 12, 1) }

  def create_trial(**attributes)
    household.recurring_payments.create!({ name: "Disney+", flow: "expense", kind: "subscription", account_id: checking.id,
                                           amount_input: "8,99", frequency: "monthly", starts_on: Date.new(2026, 12, 3),
                                           priority: "trial", trial_ends_on: Date.new(2026, 12, 10) }.merge(attributes))
  end

  def movements(payment)
    Transaction.where(recurring_payment_id: payment.id)
  end

  it "exige la fecha de fin con la prioridad de prueba y la descarta con otra prioridad" do
    payment = household.recurring_payments.new(name: "Disney+", flow: "expense", account_id: checking.id, amount_input: "8,99",
                                               frequency: "monthly", starts_on: Date.new(2026, 12, 3), priority: "trial")
    expect(payment).not_to be_valid
    expect(payment.errors[:trial_ends_on]).to be_present

    payment.assign_attributes(priority: "essential", trial_ends_on: Date.new(2026, 12, 10))
    expect(payment).to be_valid
    expect(payment.trial_ends_on).to be_nil
  end

  it "no genera nada durante la prueba; la primera ocurrencia es la siguiente al fin" do
    payment = create_trial
    payment.generate_scheduled!(through: Date.new(2026, 12, 31))

    expect(movements(payment)).to be_empty
    expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 3))
  end

  it "el job cierra la prueba al día siguiente de su fin y empieza a generar" do
    payment = create_trial(starts_on: Date.new(2026, 12, 10))

    travel_to Date.new(2026, 12, 10)
    RecurringPayments::GenerateJob.perform_now
    expect(payment.reload).to be_priority_trial

    travel_to Date.new(2026, 12, 11)
    RecurringPayments::GenerateJob.perform_now
    expect(payment.reload.priority).to be_nil
    expect(movements(payment)).to be_empty

    travel_to Date.new(2027, 1, 5)
    RecurringPayments::GenerateJob.perform_now
    expect(movements(payment).pluck(:date)).to eq([ Date.new(2027, 1, 10) ])
  end

  it "los vencimientos no muestran las ocurrencias de la prueba ni ofrecen registrarlas" do
    payment = create_trial(frequency: "weekly", starts_on: Date.new(2026, 12, 3))

    items = RecurringPayments::Upcoming.new(household, to: Date.new(2026, 12, 20)).items
    expect(items.map(&:date)).to eq([ Date.new(2026, 12, 17) ])
    expect(payment.next_occurrence_pending?).to be(false)
  end

  it "avisa de las pruebas que acaban en los próximos 3 días, no antes" do
    ending = create_trial(name: "Disney+", trial_ends_on: Date.new(2026, 12, 4))
    create_trial(name: "Max", trial_ends_on: Date.new(2026, 12, 5))
    create_trial(name: "Pausada", trial_ends_on: Date.new(2026, 12, 2)).update_column(:status, "paused")

    expect(described_class.trials_ending.map(&:name)).to eq([ ending.name ])
    expect(described_class.trials_ending(Date.new(2026, 12, 2)).map(&:name)).to eq([ "Disney+", "Max" ])
  end
end
