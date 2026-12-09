require "rails_helper"

# Aportaciones (US-0406, PRD-F4 §5)
RSpec.describe Contribution do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:insurance) { create(:goal, :sinking_fund, household: household, name: "Seguro del coche", target_cents: 60_000) }

  def contribute(goal = insurance, **attributes)
    described_class.create!(goal: goal, date: Date.new(2026, 12, 10), **attributes)
  end

  def current(goal)
    Goal.with_contributed.find(goal.id).current_cents
  end

  it "una aportación manual sube el progreso de la hucha" do
    contribute(amount_input: "50")

    expect(current(insurance)).to eq(5_000)
  end

  it "una aportación negativa es una retirada" do
    contribute(amount_input: "50")
    contribute(amount_input: "-50")
    contribute(amount_input: "−10,5")

    expect(described_class.pluck(:amount_cents)).to contain_exactly(5_000, -5_000, -1_050)
    expect(current(insurance)).to eq(-1_050)
  end

  it "en build_up se suman al importe inicial; en pay_down cuentan solo ellas" do
    fund = create(:goal, household: household, target_cents: 100_000, starting_cents: 20_000)
    payoff = create(:goal, :debt_payoff, household: household, target_cents: 100_000, starting_cents: 100_000)
    contribute(fund, amount_input: "100")
    contribute(payoff, amount_input: "300")

    expect([ current(fund), current(payoff) ]).to eq([ 30_000, 30_000 ])
  end

  it "el importe no puede ser cero ni faltar, ni siquiera saltándose el modelo" do
    expect(described_class.new(goal: insurance, date: Date.current, amount_input: "0")).not_to be_valid
    expect(described_class.new(goal: insurance, date: Date.current)).not_to be_valid

    contribution = contribute(amount_input: "5")
    contribution.amount_cents = 0
    expect(contribution.save(validate: false)).to be(false)
    expect(contribution.errors[:amount]).to include("no puede ser cero")
  end

  it "desde una transferencia: +50 € del lado de entrada, y no se puede enlazar dos veces" do
    transfer = Transfer.record!(household: household, from: checking, to: savings, amount_cents: 5_000, date: Date.new(2026, 12, 1))

    contribution = contribute(transaction_id: transfer.inflow.id, date: nil)
    expect(contribution).to have_attributes(amount_cents: 5_000, date: Date.new(2026, 12, 1))

    duplicate = described_class.new(goal: insurance, transaction_id: transfer.inflow.id)
    expect(duplicate.save).to be(false)
    expect(duplicate.errors[:transaction_id]).to include("ya está enlazado a una aportación")
  end

  it "la salida de una transferencia no se enlaza" do
    transfer = Transfer.record!(household: household, from: checking, to: savings, amount_cents: 5_000, date: Date.new(2026, 12, 1))

    expect(described_class.new(goal: insurance, transaction_id: transfer.outflow.id).tap(&:validate).errors[:transaction_id])
      .to be_present
  end

  it "un gasto pagado con la hucha es una retirada con su importe y deja la hucha a 0" do
    contribute(amount_input: "600")
    payment = create(:transaction, account: checking, amount_cents: -60_000, date: Date.new(2027, 3, 5), payee: "Seguro")

    contribute(transaction_id: payment.id, date: nil)
    expect(described_class.last).to have_attributes(amount_cents: -60_000, date: Date.new(2027, 3, 5))
    expect(current(insurance)).to eq(0)
    expect(payment.reload).to have_attributes(amount_cents: -60_000, category_id: nil)
  end

  it "el importe escrito manda sobre el del movimiento" do
    payment = create(:transaction, account: checking, amount_cents: -60_000)

    expect(contribute(transaction_id: payment.id, amount_input: "-200").amount_cents).to eq(-20_000)
  end

  it "rechaza movimientos de otro hogar, en otra moneda, programados o ajustes" do
    foreign = create(:transaction)
    usd = create(:transaction, account: create(:account, household: household, currency: "USD"))
    scheduled = create(:transaction, :scheduled, account: checking)
    adjustment = create(:transaction, account: checking, adjustment: true)

    [ foreign, usd, scheduled, adjustment ].each do |movement|
      expect(described_class.new(goal: insurance, transaction_id: movement.id)).not_to be_valid
    end
  end

  it "una meta que sigue una cuenta no admite aportaciones" do
    linked = create(:goal, household: household, progress_source: "account", account_id: savings.id)

    expect(described_class.new(goal: linked, amount_input: "5", date: Date.current).tap(&:validate).errors[:goal]).to be_present
  end

  it "la hucha se completa sola al llegar al 100 % y no se reabre al retirar" do
    contribute(amount_input: "600")
    expect(insurance.reload).to be_completed

    contribute(amount_input: "-600")
    expect(insurance.reload).to be_completed
  end

  it "borrar el movimiento borra su aportación; una meta con aportaciones no se borra" do
    payment = create(:transaction, account: checking, amount_cents: 2_000)
    contribute(transaction_id: payment.id)
    contribute(amount_input: "10")

    expect { payment.destroy! }.to change(described_class, :count).by(-1)
    expect(insurance.destroy).to be(false)
    expect(insurance.errors[:base]).to be_present
  end

  it "solo ofrece para enlazar movimientos reales del hogar en su moneda, sin enlazar" do
    transfer = Transfer.record!(household: household, from: checking, to: savings, amount_cents: 5_000, date: Date.new(2026, 12, 1))
    expense = create(:transaction, account: checking)
    linked = create(:transaction, account: checking)
    contribute(transaction_id: linked.id)
    create(:transaction, :scheduled, account: checking)
    create(:transaction, account: create(:account, household: household, currency: "USD"))

    expect(described_class.linkable_transactions(insurance)).to contain_exactly(transfer.inflow, expense)
  end
end
