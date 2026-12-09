require "rails_helper"

# Crear una meta (US-0401)
RSpec.describe Goal do
  let(:household) { create(:household, base_currency: "EUR") }

  def build_goal(**attributes)
    household.goals.new(name: "Fondo de emergencia", kind: "savings", target_input: "10.000", **attributes)
  end

  it "una meta de ahorro queda activa, acumula, en la moneda del hogar y al 0 %" do
    goal = build_goal
    goal.save!

    expect(goal).to have_attributes(status: "active", direction: "build_up", progress_source: "contributions",
                                    currency: "EUR", target_cents: 1_000_000, starting_cents: 0, progress: 0)
  end

  it "una de amortización reduce una deuda (pay_down), aunque se pida otra dirección" do
    goal = build_goal(name: "Amortizar préstamo coche", kind: "debt_payoff", direction: "build_up")
    goal.save!

    expect(goal).to be_pay_down
  end

  it "el resto de tipos acumulan" do
    %w[ savings sinking_fund other ].each do |kind|
      expect(build_goal(kind: kind).tap(&:validate).direction).to eq("build_up")
    end
  end

  it "la moneda es la base del hogar" do
    household.update!(base_currency: "USD")
    expect(build_goal.tap(&:save!).currency).to eq("USD")
  end

  it "admite coma decimal y miles con punto en los importes" do
    goal = build_goal(target_input: "1.234,56", starting_input: "200,5")
    goal.save!

    expect(goal).to have_attributes(target_cents: 123_456, starting_cents: 20_050)
    expect(goal.target_input).to eq("1234,56")
  end

  it "el objetivo es obligatorio y mayor que cero" do
    expect(build_goal(target_input: "").tap(&:validate).errors[:target]).to be_present
    expect(build_goal(target_input: "0").tap(&:validate).errors[:target]).to include("debe ser mayor que cero")
    expect(build_goal(target_input: "abc").tap(&:validate).errors[:target]).to be_present
  end

  it "el importe inicial vacío es 0 y no puede ser negativo ni texto" do
    expect(build_goal(starting_input: "").tap(&:save!).starting_cents).to eq(0)
    expect(build_goal(starting_input: "xx").tap(&:validate).errors[:starting]).to be_present
  end

  it "el objetivo saltándose el modelo lo para la BD, con error traducido" do
    goal = build_goal.tap(&:save!)
    goal.target_cents = 0
    expect(goal.save(validate: false)).to be(false)
    expect(goal.errors[:target]).to include("debe ser mayor que cero")
  end

  it "la fuente cuenta exige una cuenta" do
    goal = build_goal(progress_source: "account")
    expect(goal).not_to be_valid
    expect(goal.errors[:account_id]).to be_present
  end

  it "una hucha no puede seguir una cuenta" do
    goal = build_goal(kind: "sinking_fund", progress_source: "account")
    expect(goal).not_to be_valid
    expect(goal.errors[:progress_source]).to be_present
  end

  it "la fecha objetivo no puede ser anterior al inicio" do
    goal = build_goal(starts_on: Date.new(2027, 1, 1), target_on: Date.new(2026, 12, 1))
    expect(goal).not_to be_valid
    expect(goal.errors[:target_on]).to be_present
  end

  it "un estado o prioridad fuera de lista no es válido" do
    expect(build_goal(priority: "urgent")).not_to be_valid
    expect(build_goal(status: "done")).not_to be_valid
  end

  it "ordena en marcha primero, luego por prioridad y nombre" do
    create(:goal, household: household, name: "B", priority: "low")
    create(:goal, household: household, name: "C", status: "completed", priority: "high")
    create(:goal, household: household, name: "A", priority: "high")
    create(:goal, household: household, name: "D", status: "paused")

    expect(household.goals.ordered.map(&:name)).to eq(%w[ A B D C ])
  end
end
