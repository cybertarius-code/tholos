require "rails_helper"
require "fugit"

RSpec.describe NetWorth::SnapshotJob do
  it "guarda el cierre del mes anterior de cada hogar y es idempotente" do
    accounts = create_list(:account, 2, opening_balance_cents: 10_000)
    create(:transaction, account: accounts.first, amount_cents: -1_000, date: Date.new(2027, 2, 28))
    create(:transaction, account: accounts.first, amount_cents: -5_000, date: Date.new(2027, 3, 1))
    # 02:00 en Madrid: en UTC, 01:00
    travel_to Time.utc(2027, 3, 1, 1, 0)

    2.times { described_class.perform_now }

    rows = NetWorthSnapshot.order(:household_id).pluck(:household_id, :date, :source, :net_worth_cents)
    expect(rows).to eq([ [ accounts.first.household_id, Date.new(2027, 2, 28), "auto", 9_000 ],
                         [ accounts.last.household_id, Date.new(2027, 2, 28), "auto", 10_000 ] ])
  end

  it "en enero guarda el 31 de diciembre del año anterior" do
    create(:account)
    travel_to(Time.zone.local(2027, 1, 1, 2)) { described_class.perform_now }

    expect(NetWorthSnapshot.pluck(:date)).to eq([ Date.new(2026, 12, 31) ])
  end

  it "está programado el día 1 a las 02:00 Europe/Madrid en producción" do
    task = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "snapshot_net_worth")

    expect(task["class"]).to eq(described_class.name)
    expect(Fugit.parse(task["schedule"]).to_cron_s).to eq("0 2 1 * * Europe/Madrid")
  end
end
