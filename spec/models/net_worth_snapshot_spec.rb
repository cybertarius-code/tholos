require "rails_helper"

# Snapshots del patrimonio (US-0508)
RSpec.describe NetWorthSnapshot do
  let(:household) { create(:household) }
  let(:today) { Date.new(2026, 12, 22) }
  let!(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000) }

  before { travel_to today }

  def capture(source: "manual", on: today)
    described_class.capture!(household, source: source, on: on)
  end

  def lines_of(snapshot)
    NetWorthLine.where(net_worth_snapshot_id: snapshot.id).order(:id).map { |line| [ line.item_type, line.item_id, line.label, line.classification, line.amount_cents ] }
  end

  describe ".capture!" do
    it "guarda totales en positivo y una línea por cuenta, posición y bien incluidos" do
      loan = create(:account, household: household, name: "Préstamo", kind: "loan", opening_balance_cents: -800_000)
      create(:account, household: household, name: "Comunes", opening_balance_cents: 1, include_in_net_worth: false)
      create(:account, household: household, name: "Dólares", opening_balance_cents: 1, currency: "USD")
      car = create(:asset, household: household, name: "Coche", loan_account_id: loan.id)
      security = create(:security, household: household, name: "Fondo")
      broker = create(:account, household: household, name: "Broker", kind: "investment", opening_balance_cents: 95_000)
      holding = create(:holding, household: household, account: broker, security: security)
      create(:trade, holding: holding)
      create(:price, security: security, price_cents: 10_100)

      snapshot = capture
      expect(snapshot).to have_attributes(date: today, source: "manual", currency: "EUR", assets_cents: 1_801_000,
                                          liabilities_cents: 800_000, net_worth_cents: 1_001_000)
      expect(lines_of(snapshot)).to contain_exactly(
        [ "Account", checking.id, "Corriente", "cash", 500_000 ], [ "Account", loan.id, "Préstamo", "liabilities", -800_000 ],
        [ "Account", broker.id, "Broker", "investments", 0 ], [ "Holding", holding.id, "Fondo · Broker", "investments", 101_000 ],
        [ "Asset", car.id, "Coche", "assets", 1_200_000 ]
      )
    end

    it "manual sustituye al del mismo día, sin duplicar líneas" do
      first = capture
      create(:transaction, account: checking, amount_cents: -100_000, date: today)

      expect(capture.id).to eq(first.id)
      expect(first.reload.net_worth_cents).to eq(400_000)
      expect(lines_of(first).size).to eq(1)
    end

    it "auto no pisa uno que ya existe" do
      manual = capture
      create(:transaction, account: checking, amount_cents: -100_000, date: today)

      expect(capture(source: "auto").id).to eq(manual.id)
      expect(manual.reload).to have_attributes(source: "manual", net_worth_cents: 500_000)
    end

    it "un descubierto cuenta como pasivo y una tarjeta con saldo a favor, como activo" do
      checking.update!(opening_amount: "-50")
      expect(capture).to have_attributes(assets_cents: 0, liabilities_cents: 5_000, net_worth_cents: -5_000)

      create(:account, :credit_card, household: household, opening_balance_cents: 2_000)
      expect(capture).to have_attributes(assets_cents: 2_000, liabilities_cents: 5_000, net_worth_cents: -3_000)
    end

    it "lo excluido no entra y, al reactivarlo, vuelve en el siguiente (US-0510)" do
      asset = create(:asset, household: household, purchase_price_cents: 1_000, include_in_net_worth: false)
      expect(capture.net_worth_cents).to eq(500_000)

      asset.update!(include_in_net_worth: true)
      expect(capture.net_worth_cents).to eq(501_000)
    end
  end

  it "recalculate! rehace el desglose en su fecha y sigue siendo automático" do
    november = Date.new(2026, 11, 30)
    snapshot = capture(source: "auto", on: november)
    create(:transaction, account: checking, amount_cents: -1_000, date: november)
    create(:transaction, account: checking, amount_cents: -5_000, date: today)

    described_class.find(snapshot.id).recalculate!
    expect(snapshot.reload).to have_attributes(source: "auto", date: november, net_worth_cents: 499_000)
    expect(lines_of(snapshot).map(&:last)).to eq([ 499_000 ])
  end

  it "recalcular un automático guardado sin tipos incluye los dólares, con el tipo de su fecha (US-0613)" do
    november = Date.new(2026, 11, 30)
    usd = create(:account, household: household, name: "Dólares", currency: "USD", opening_balance_cents: 100_000)
    snapshot = capture(source: "auto", on: november)
    expect(snapshot.net_worth_cents).to eq(500_000)

    create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 27), rate: "1.2500")
    create(:exchange_rate, currency: "USD", date: today, rate: "1.0000")
    described_class.find(snapshot.id).recalculate!

    expect(snapshot.reload).to have_attributes(source: "auto", currency: "EUR", net_worth_cents: 580_000)
    expect(lines_of(snapshot)).to include([ "Account", usd.id, "Dólares", "cash", 80_000 ])
    expect(lines_of(snapshot).sum(&:last)).to eq(snapshot.net_worth_cents)
  end

  describe ".for_totals" do
    def totals(date: "2026-03-31", assets: "10.000", liabilities: "")
      described_class.for_totals(household, { date: date, assets_input: assets, liabilities_input: liabilities })
    end

    it "guarda un mes pasado con solo los totales; repetir la fecha lo corrige" do
      expect(totals(liabilities: "2.500,50").tap(&:save!)).to have_attributes(source: "manual", net_worth_cents: 749_950)
      expect(totals.save).to be(true)
      expect(described_class.where(household_id: household.id).pluck(:date, :net_worth_cents)).to eq([ [ Date.new(2026, 3, 31), 1_000_000 ] ])
    end

    it "no pisa uno con desglose" do
      capture(on: Date.new(2026, 3, 31))
      snapshot = totals

      expect(snapshot.save).to be(false)
      expect(snapshot.errors.details[:date]).to eq([ { error: :taken } ])
    end

    it "valida fecha e importes" do
      { { date: "2027-01-01" } => [ :date, :in_the_future ], { date: "" } => [ :date, :blank ], { assets: "" } => [ :assets, :blank ],
        { assets: "x" } => [ :assets, :not_a_number ], { liabilities: "-1" } => [ :liabilities, :negative ] }.each do |input, (field, error)|
        snapshot = totals(**input)
        expect(snapshot).not_to be_valid
        expect(snapshot.errors.details[field]).to eq([ { error: error } ])
      end
    end
  end

  it "la BD exige que el neto cuadre" do
    expect { capture.update_column(:net_worth_cents, 1) }.to raise_error(ActiveRecord::StatementInvalid, /net_worth_snapshots_neto_cuadra/)
  end
end
