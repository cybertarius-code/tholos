require "rails_helper"

RSpec.describe RecurringPayments::Candidates do
  let(:household) { create(:household) }
  let(:account) { create(:account, household: household) }
  let(:today) { Date.new(2027, 3, 10) }

  # Netflix el 31/12, el 31/01 y el 28/02: 31 y 28 días
  let(:month_ends) { [ Date.new(2026, 12, 31), Date.new(2027, 1, 31), Date.new(2027, 2, 28) ] }

  def charge(payee, cents, dates, **attributes)
    dates.each_with_index do |date, index|
      create(:transaction, account: account, payee: payee, amount_cents: -Array(cents).then { |list| list[index] || list.last }, date: date, **attributes)
    end
  end

  def candidates(today: self.today)
    described_class.new(household, today: today).all
  end

  it "propone tres cargos mensuales de importe parecido, con meses de 28 a 31 días" do
    category = create(:category, household: household)
    charge("NETFLIX", [ 1_299, 1_299, 1_399 ], month_ends, category: category)

    expect(candidates.sole).to have_attributes(name: "NETFLIX", count: 3, amount_cents: 1_399, account_id: account.id,
                                               category_id: category.id, next_due_on: Date.new(2027, 3, 31))
  end

  it "reconoce el beneficiario aunque cambien la tarjeta y los identificadores del concepto" do
    month_ends.each_with_index { |date, index| charge("COMPRA TARJ. 5402XXXXXXXX123#{index} SPOTIFY-STOCKHOLM", 1_099, [ date ]) }

    expect(candidates.sole.name).to eq("SPOTIFY-STOCKHOLM")
  end

  it "no propone dos cargos, saltos de mes, importes que varían ni lo que dejó de cobrarse" do
    charge("DOS", 1_000, month_ends.last(2))
    charge("BIMESTRAL", 1_000, [ Date.new(2026, 10, 5), Date.new(2026, 12, 5), Date.new(2027, 2, 5) ])
    charge("LUZ", [ 4_000, 6_000, 9_000 ], month_ends)
    charge("ANTIGUA", 1_000, [ Date.new(2026, 10, 5), Date.new(2026, 11, 5), Date.new(2026, 12, 5) ])

    expect(candidates).to be_empty
  end

  it "no propone las compras habituales" do
    weekly = (0..11).map { |week| today - 7 * week }
    charge("MERCADONA", [ 4_210, 8_735, 3_120, 6_480, 5_015, 9_940, 2_260, 7_105, 4_875, 3_690, 8_020, 5_555 ], weekly)
    charge("PANADERIA", 500, weekly)
    # Una tienda con tres compras que por azar parecen mensuales
    charge("AMAZON", 2_000, month_ends)
    charge("AMAZON", [ 700, 1_150, 3_300, 9_000, 15_000 ], [ 3, 17, 26, 41, 66 ].map { |days| today - days })

    expect(candidates).to be_empty
  end

  it "separa dos suscripciones del mismo beneficiario" do
    charge("APPLE.COM/BILL", 299, month_ends)
    charge("APPLE.COM/BILL", 1_095, month_ends)

    expect(candidates.map(&:amount_cents)).to contain_exactly(299, 1_095)
  end

  it "excluye transferencias, ajustes, programados, movimientos con recurrente, cuentas cerradas y otros hogares" do
    payment = create(:recurring_payment, account: account, amount_cents: 99_900)
    charge("AJUSTE", 1_000, month_ends, adjustment: true)
    charge("PROGRAMADO", 1_000, month_ends, status: "scheduled")
    charge("ENLAZADO", 1_000, month_ends, recurring_payment: payment)
    month_ends.each { |date| create(:transaction, payee: "AJENO", amount_cents: -1_000, date: date) }
    closed = create(:account, household: household)
    month_ends.each { |date| create(:transaction, account: closed, payee: "CERRADA", amount_cents: -1_000, date: date) }
    closed.update_columns(status: "closed")

    expect(candidates).to be_empty
  end

  describe "lo que ya está dado de alta" do
    before { charge("NETFLIX.COM", 1_399, month_ends) }

    it "no se propone con el mismo nombre, ni con otro si coinciden cuenta, importe y día" do
      payment = create(:recurring_payment, account: account, name: "Netflix", starts_on: Date.new(2027, 3, 15))
      expect(candidates).to be_empty

      payment.update_columns(name: "Series", next_due_on: Date.new(2027, 3, 1))
      expect(candidates).to be_empty

      payment.update_columns(next_due_on: Date.new(2027, 3, 15))
      expect(candidates.size).to eq(1)
    end

    it "se propone si está cancelado y se sigue cobrando" do
      create(:recurring_payment, account: account, name: "Netflix", status: "cancelled")
      expect(candidates.size).to eq(1)
    end
  end

  it "no vuelve a proponer lo descartado, pero sí otra suscripción del mismo beneficiario" do
    charge("APPLE.COM/BILL", 299, month_ends)
    charge("APPLE.COM/BILL", 1_095, month_ends)
    RecurringCandidateDismissal.create!(household: household, payee_key: candidates.first.payee_key, amount_cents: 299)

    expect(candidates.map(&:amount_cents)).to eq([ 1_095 ])
  end
end
