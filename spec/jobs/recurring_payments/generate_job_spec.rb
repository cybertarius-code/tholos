require "rails_helper"
require "fugit"

RSpec.describe RecurringPayments::GenerateJob do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household) }

  before { travel_to Date.new(2026, 12, 1) }

  it "genera los pagos activos de todos los hogares y es idempotente" do
    netflix = create(:recurring_payment, account: checking, starts_on: Date.new(2026, 12, 6))
    other = create(:recurring_payment, starts_on: Date.new(2026, 12, 3))
    paused = create(:recurring_payment, account: checking, status: "paused", starts_on: Date.new(2026, 12, 2))

    2.times { described_class.perform_now }

    expect(Transaction.where(recurring_payment_id: netflix.id).pluck(:date)).to eq([ Date.new(2026, 12, 6) ])
    expect(Transaction.where(recurring_payment_id: other.id).pluck(:date)).to eq([ Date.new(2026, 12, 3) ])
    expect(Transaction.where(recurring_payment_id: paused.id)).to be_empty
  end

  it "está programado a las 06:00 Europe/Madrid en producción" do
    task = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml"))
      .dig("production", "generate_recurring_payments")

    expect(task["class"]).to eq(described_class.name)
    expect(Fugit.parse(task["schedule"]).to_cron_s).to eq("0 6 * * * Europe/Madrid")
  end
end
