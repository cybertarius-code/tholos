require "rails_helper"
require "fugit"

RSpec.describe Alerts::DailyJob do
  include ActiveJob::TestHelper

  let(:membership) { create(:membership) }
  let(:household) { membership.household }
  let(:user) { membership.user }
  let(:account) { create(:account, household: household, name: "Cuenta ES9121000418450200051332") }
  let(:mails) { ActionMailer::Base.deliveries }
  let(:today) { Date.new(2027, 1, 15) }

  before { travel_to today }

  def run
    perform_enqueued_jobs { described_class.perform_later }
  end

  it "con todo apagado no envía nada" do
    create(:recurring_payment, account: account, starts_on: today)
    create(:notification_preference, membership: membership, enabled: false)

    expect { run }.not_to change(mails, :count)
  end

  it "junta los avisos en un correo y no los repite; sin nada nuevo no envía" do
    %w[ upcoming_payment goal_behind ].each { |kind| create(:notification_preference, membership: membership, kind: kind) }
    create(:recurring_payment, account: account, name: "Netflix", starts_on: today + 3)
    create(:goal, household: household, name: "Viaje", starts_on: today - 100, target_on: today + 100)

    expect { run }.to change(mails, :count).by(1)
    expect(mails.last).to have_attributes(to: [ user.email_address ], subject: "Tienes 2 avisos")
    [ mails.last.html_part, mails.last.text_part ].each do |part|
      expect(part.decoded).to include("Netflix vence el 18/01", "13,99 €", "Viaje va con retraso")
      expect(part.decoded).not_to include("ES9121")
    end

    expect { run }.not_to change(mails, :count)
    travel_to today + 1
    expect { run }.not_to change(mails, :count)
  end

  it "avisa de nuevo del siguiente vencimiento y de la meta el mes siguiente" do
    create(:notification_preference, membership: membership, kind: "goal_behind")
    create(:goal, household: household, name: "Viaje", starts_on: today - 100, target_on: today + 100)
    run
    travel_to Date.new(2027, 2, 1)

    expect { run }.to change(mails, :count).by(1)
    expect(mails.last.subject).to eq("Viaje va con retraso")
  end

  it "si el correo falla no da los avisos por enviados, y lo reintenta" do
    create(:notification_preference, membership: membership)
    create(:recurring_payment, account: account, starts_on: today)
    allow(AlertsMailer).to receive(:daily).and_raise(Net::OpenTimeout)

    expect { Alerts::DeliverJob.perform_now(user) }.to have_enqueued_job(Alerts::DeliverJob).with(user)
    expect(AlertDelivery.count).to eq(0)
  end

  it "nadie recibe lo de otro hogar" do
    create(:notification_preference, membership: membership)
    other = create(:notification_preference)
    create(:recurring_payment, account: account, name: "Mío", starts_on: today)
    create(:recurring_payment, account: create(:account, household: other.household), name: "Ajeno", starts_on: today)
    run

    by_user = mails.last(2).index_by { |mail| mail.to.sole }
    expect(by_user.fetch(user.email_address).subject).to eq("Mío vence hoy")
    expect(by_user.fetch(other.user.email_address).subject).to eq("Ajeno vence hoy")
    expect(by_user.fetch(user.email_address).text_part.decoded).not_to include("Ajeno")
  end

  it "fija el fondo claro, para que se lea también en modo oscuro" do
    create(:notification_preference, membership: membership)
    create(:recurring_payment, account: account, starts_on: today)
    run

    html = Nokogiri::HTML(mails.last.html_part.decoded)
    expect(html.at_css("body")["style"]).to include("background-color: #ffffff")
    expect(html.at_css("meta[name='color-scheme']")["content"]).to eq("light")
  end

  it "permite la baja con un clic desde el cliente de correo" do
    create(:notification_preference, membership: membership)
    create(:recurring_payment, account: account, starts_on: today)
    run

    expect(mails.last["List-Unsubscribe"].value).to match(%r{\A<http://example\.com/avisos/baja/[^>]+>\z})
    expect(mails.last["List-Unsubscribe-Post"].value).to eq("List-Unsubscribe=One-Click")
  end

  it "está programado a la 01:00 Europe/Madrid en producción" do
    task = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "send_daily_alerts")

    expect(task["class"]).to eq(described_class.name)
    expect(Fugit.parse(task["schedule"]).to_cron_s).to eq("0 1 * * * Europe/Madrid")
  end
end
