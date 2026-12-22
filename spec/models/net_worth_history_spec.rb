require "rails_helper"

# Evolución del patrimonio (US-0509)
RSpec.describe NetWorth::History do
  let(:household) { create(:household) }
  let(:today) { Date.new(2026, 12, 22) }

  def snapshot(date, cents = 1_000, **attributes)
    create(:net_worth_snapshot, household: household, date: date, assets_cents: cents, **attributes)
  end

  def history(range = nil)
    described_class.new(household, range: range, on: today)
  end

  it "por defecto, los últimos 24 meses en orden; el rango lo cambia" do
    dates = [ Date.new(2020, 1, 31), Date.new(2023, 1, 31), Date.new(2025, 1, 31), Date.new(2026, 11, 30) ]
    dates.reverse_each { |date| snapshot(date) }

    expect(history).to have_attributes(range: "24", short?: false)
    { nil => 2, "raro" => 2, "12" => 1, "24" => 2, "60" => 3, "todo" => 4 }.each do |range, count|
      expect(history(range).points.map(&:date)).to eq(dates.last(count))
    end
  end

  it "composición por clase con su signo; los de solo totales no la tienen" do
    travel_to today
    create(:account, household: household, opening_balance_cents: 5_000)
    create(:account, household: household, opening_balance_cents: 2_000, kind: "savings")
    create(:account, :credit_card, household: household, opening_balance_cents: -1_000)
    snapshot(Date.new(2026, 10, 31))
    NetWorthSnapshot.capture!(household, source: "auto", on: Date.new(2026, 11, 30))

    totals_only, captured = history.points
    expect(totals_only).to have_attributes(net_worth_cents: 1_000, composition: nil)
    expect(captured).to have_attributes(net_worth_cents: 6_000,
                                        composition: { "cash" => 7_000, "investments" => 0, "assets" => 0, "liabilities" => -1_000 })
  end

  it "previous es el último anterior a hoy, también fuera del rango" do
    expect(history.previous).to be_nil
    old = snapshot(Date.new(2020, 1, 31))
    snapshot(today)

    expect(history("12").previous).to eq(old)
  end

  it "deja fuera otras monedas y otros hogares" do
    snapshot(Date.new(2026, 11, 30), currency: "USD")
    create(:net_worth_snapshot)

    expect(history).to have_attributes(any?: false, points: [], short?: true)
  end
end
