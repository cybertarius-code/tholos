require "rails_helper"

# Progreso de una meta (US-0403, PRD-F4 §5 y §10)
RSpec.describe Goal, "progreso" do
  let(:household) { create(:household) }
  let(:today) { Date.new(2026, 12, 10) }

  around { |example| travel_to(today) { example.run } }

  def goal(**attributes)
    household.goals.create!(name: "Fondo", kind: "savings", target_input: "10.000", starting_input: "4.000", **attributes)
  end

  it "10 000 € con 4 000 € alcanzados: 40 %, faltan 6 000 € y los días hasta la fecha" do
    fund = goal(target_on: today + 40)

    expect(fund).to have_attributes(progress: Rational(2, 5), remaining_cents: 600_000, days_left: 40)
  end

  it "ritmo necesario: restante / meses (días / 30,44) hasta la fecha, redondeado al céntimo hacia arriba" do
    expect(goal(target_on: today + 40).required_monthly_cents).to eq(456_600)
  end

  it "sin fecha objetivo no hay días ni ritmo" do
    fund = goal
    expect(fund).to have_attributes(days_left: nil, required_monthly_cents: nil)
  end

  it "sin ritmo si está completada o la fecha ya pasó" do
    expect(goal(target_on: today + 40, starting_input: "10.000").required_monthly_cents).to be_nil
    expect(goal(target_on: today + 40, status: "completed").required_monthly_cents).to be_nil
    expect(goal(starts_on: today - 100, target_on: today - 1).required_monthly_cents).to be_nil
  end

  it "amortizar con un préstamo (saldo negativo): el progreso es lo amortizado sobre el objetivo" do
    loan = create(:account, household: household, kind: "loan", opening_balance_cents: -800_000)
    payoff = household.goals.create!(name: "Préstamo", kind: "debt_payoff", progress_source: "account", account_id: loan.id)
    create(:transaction, account: loan, amount_cents: 200_000, date: today)

    reloaded = described_class.find(payoff.id)
    expect(reloaded).to have_attributes(progress: Rational(1, 4), remaining_cents: 600_000)
  end

  describe "estado" do
    it "en curso, pausada, archivada y completada (guardada o al 100 %)" do
      expect(goal.state).to eq("on_track")
      expect(goal(status: "paused").state).to eq("paused")
      expect(goal(status: "archived").state).to eq("archived")
      expect(goal(status: "completed", starting_input: "0").state).to eq("completed")
      expect(goal(starting_input: "10.000").state).to eq("completed")
    end

    it "retrasada por debajo de la línea recta entre las dos fechas; justo en el borde, en curso" do
      # A mitad de plazo (100 de 200 días): se espera el 50 %
      dates = { starts_on: today - 100, target_on: today + 100 }

      expect(goal(**dates, starting_input: "4.999,99").state).to eq("behind")
      expect(goal(**dates, starting_input: "5.000").state).to eq("on_track")
    end

    it "sin las dos fechas, o antes de empezar, nunca está retrasada" do
      expect(goal(target_on: today + 10, starting_input: "0").state).to eq("on_track")
      expect(goal(starts_on: today - 300, starting_input: "0").state).to eq("on_track")
      expect(goal(starts_on: today + 1, target_on: today + 30, starting_input: "0").state).to eq("on_track")
    end

    it "con la fecha pasada y sin llegar, retrasada" do
      expect(goal(starts_on: today - 30, target_on: today - 1).state).to eq("behind")
    end
  end

  describe ".complete_reached!" do
    it "guarda como completadas las activas al 100 %, en memoria también, y no toca las demás" do
      reached = goal(starting_input: "10.000")
      paused = goal(starting_input: "10.000", status: "paused")
      pending = goal

      described_class.complete_reached!([ reached, paused, pending ])

      expect(reached).to have_attributes(status: "completed", changed?: false)
      expect(reached.reload).to be_completed
      expect(paused.reload).to be_paused
      expect(pending.reload).to be_active
    end

    it "una completada no vuelve a activa al bajar del 100 %" do
      savings = create(:account, household: household, kind: "savings", opening_balance_cents: 1_000_000)
      linked = goal(progress_source: "account", account_id: savings.id)
      described_class.complete_reached!([ linked ])
      create(:transaction, account: savings, amount_cents: -500_000, date: today)

      reloaded = described_class.find(linked.id)
      described_class.complete_reached!(described_class.load_progress([ reloaded ]))
      expect(reloaded).to have_attributes(status: "completed", state: "completed")
    end
  end
end
