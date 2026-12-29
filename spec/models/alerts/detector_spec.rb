require "rails_helper"

RSpec.describe Alerts::Detector do
  let(:membership) { create(:membership) }
  let(:household) { membership.household }
  let(:account) { create(:account, household: household) }
  let(:today) { Date.new(2027, 1, 15) }

  before { travel_to today }

  def alerts(kind, **attributes)
    preference = create(:notification_preference, membership: membership, kind: kind, **attributes)
    described_class.new(NotificationPreference.includes(:household).find(preference.id)).alerts
  end

  describe "vencimientos" do
    it "avisa de lo que vence de hoy a los días elegidos, esté generado o no" do
      generated = create(:recurring_payment, account: account, name: "Luz", starts_on: today)
      generated.generate_scheduled!(through: today)
      create(:recurring_payment, account: account, name: "Netflix", starts_on: today + 3)
      create(:recurring_payment, account: account, name: "Seguro", starts_on: today + 4)

      expect(alerts("upcoming_payment").map { |alert| [ alert.subject.name, alert.period ] })
        .to eq([ [ "Luz", today ], [ "Netflix", today + 3 ] ])
    end

    it "no avisa de ingresos, de pagos en pausa ni de los de otro hogar" do
      create(:recurring_payment, :income, account: account, starts_on: today)
      create(:recurring_payment, account: account, status: "paused", starts_on: today)
      create(:recurring_payment, starts_on: today)

      expect(alerts("upcoming_payment")).to be_empty
    end
  end

  describe "presupuesto" do
    let(:leisure) { create(:category, household: household, name: "Ocio") }

    def budget_for(month, amount_cents)
      Budget.create!(household: household, month: month).tap do |budget|
        BudgetLine.create!(budget: budget, category: leisure, amount_cents: amount_cents)
      end
    end

    def spend(cents, date)
      create(:transaction, account: account, category: leisure, amount_cents: -cents, date: date)
    end

    it "avisa de la partida que pasa del 100 %, no de la que llega justa" do
      budget_for(Date.new(2027, 1, 1), 10_000)
      spend(10_000, today - 1)
      expect(alerts("budget_exceeded")).to be_empty

      spend(1, today - 1)
      preference = NotificationPreference.includes(:household).find_by!(kind: "budget_exceeded")
      alert = described_class.new(preference).alerts.sole
      expect(alert).to have_attributes(period: Date.new(2027, 1, 1), currency: "EUR")
      expect(alert.detail.category.name).to eq("Ocio")
    end

    it "el día 1 mira el mes que acaba de cerrar" do
      budget_for(Date.new(2027, 1, 1), 10_000)
      spend(20_000, Date.new(2027, 1, 31))
      travel_to Date.new(2027, 2, 1)

      expect(alerts("budget_exceeded").sole.period).to eq(Date.new(2027, 1, 1))
    end
  end

  describe "metas" do
    let(:late) { { starts_on: today - 100, target_on: today + 100 } }

    it "avisa de las retrasadas, no de las que van bien, pausadas, archivadas o completadas" do
      create(:goal, household: household, name: "Viaje", **late)
      create(:goal, household: household, name: "Bien", starting_cents: 900_000, **late)
      create(:goal, household: household, status: "paused", **late)
      create(:goal, household: household, status: "archived", **late)
      create(:goal, household: household, name: "Hecha", status: "completed", **late)
      create(:goal, household: household, name: "Sin fecha")

      expect(alerts("goal_behind").map { |alert| [ alert.subject.name, alert.period ] }).to eq([ [ "Viaje", Date.new(2027, 1, 1) ] ])
    end
  end
end
