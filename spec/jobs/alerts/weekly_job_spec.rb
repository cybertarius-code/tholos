require "rails_helper"
require "fugit"

RSpec.describe Alerts::WeeklyJob do
  include ActiveJob::TestHelper

  let(:membership) { create(:membership) }
  let(:household) { membership.household }
  let(:account) { create(:account, household: household) }
  let(:food) { create(:category, household: household, name: "Comida") }
  let(:mails) { ActionMailer::Base.deliveries }
  # La semana anterior va del 28/12 al 03/01: dos meses y dos años
  let(:monday) { Date.new(2027, 1, 4) }

  before { travel_to monday.in_time_zone.change(hour: 8) }

  def run
    perform_enqueued_jobs { described_class.perform_later }
  end

  def enable(**attributes)
    create(:notification_preference, membership: membership, kind: "weekly_summary", **attributes)
  end

  it "resume la semana anterior de lunes a domingo, con el presupuesto y los próximos pagos" do
    enable
    { Date.new(2026, 12, 27) => 9_900, Date.new(2026, 12, 28) => 1_000, Date.new(2027, 1, 3) => 2_550, monday => 7_700 }.each do |date, cents|
      create(:transaction, account: account, category: food, amount_cents: -cents, date: date)
    end
    budget = Budget.create!(household: household, month: Date.new(2027, 1, 1))
    BudgetLine.create!(budget: budget, category: food, amount_cents: 5_000)
    create(:recurring_payment, account: account, name: "Netflix", starts_on: monday + 6)
    create(:recurring_payment, account: account, name: "Seguro", starts_on: monday + 7)

    expect { run }.to change(mails, :count).by(1)
    expect(mails.last.subject).to eq("Tu semana: del 28/12 al 03/01")
    [ mails.last.html_part, mails.last.text_part ].each do |part|
      body = part.decoded
      expect(body).to include("35,50 €", "Comida", "102,50 € de 50,00 €", "Partidas superadas: Comida", "10/01 · Netflix")
      expect(body).not_to include("Seguro")
    end
    File.write("/tmp/it17-semana.html", mails.last.html_part.decoded) if ENV["SHOTS"]
  end

  it "da las mismas cifras que el informe para esos días, con los USD convertidos" do
    dollars = create(:account, household: household, currency: "USD")
    ExchangeRate.create!(currency: "USD", date: Date.new(2026, 12, 28), rate: 1.25)
    create(:transaction, account: dollars, category: food, amount_cents: -1_000, date: Date.new(2026, 12, 29))

    summary = Alerts::WeeklySummary.new(household)
    expect(summary.report.expense_cents).to eq(800)
    expect(summary.report.expense_cents)
      .to eq(Reports::Period.new(household, Date.new(2026, 12, 28)..Date.new(2027, 1, 3)).expense_cents)
  end

  it "sin movimientos lo dice y enseña los próximos pagos" do
    enable
    create(:recurring_payment, account: account, name: "Netflix", starts_on: monday)
    run

    expect(mails.last.text_part.decoded).to include("No hubo movimientos esta semana.", "04/01 · Netflix")
  end

  it "no envía nada apagado, ni dos veces la misma semana" do
    preference = enable(enabled: false)
    expect { run }.not_to change(mails, :count)

    preference.update!(enabled: true)
    expect { 2.times { run } }.to change(mails, :count).by(1)

    travel_to monday + 7
    expect { run }.to change(mails, :count).by(1)
  end

  it "su enlace de baja apaga solo el resumen, y el del correo diario no lo toca" do
    summary = enable
    daily = create(:notification_preference, membership: membership)
    run

    token = mails.last["List-Unsubscribe"].value[%r{baja/([^>]+)>}, 1]
    expect(NotificationPreference.from_unsubscribe_token(token)).to contain_exactly(summary)
    expect(NotificationPreference.from_unsubscribe_token(NotificationPreference.unsubscribe_token(membership.user))).to contain_exactly(daily)
  end

  it "está programado los lunes a las 08:00 Europe/Madrid en producción" do
    task = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "send_weekly_summaries")

    expect(task["class"]).to eq(described_class.name)
    expect(Fugit.parse(task["schedule"]).to_cron_s).to eq("0 8 * * 1 Europe/Madrid")
  end
end
