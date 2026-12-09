require "rails_helper"

# Informe anual (US-0306)
RSpec.describe Reports::Yearly do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:usd) { create(:account, household: household, name: "USD", currency: "USD") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:groceries) { create(:category, household: household, name: "Supermercado", report_group: "essentials") }
  let(:clothes) { create(:category, household: household, name: "Ropa", report_group: "lifestyle") }

  subject(:report) { described_class.new(household, 2027) }

  def movement(cents, date, category: nil, account: checking, **attributes)
    create(:transaction, account: account, category: category, amount_cents: cents, date: date, **attributes)
  end

  it "un año sin datos: 12 meses a cero y sin tasa de ahorro" do
    expect(report).to be_empty
    expect(report.months.size).to eq(12)
    expect(report.months.map(&:month)).to eq((1..12).map { |number| Date.new(2027, number) })
    expect(report.months.map(&:income_cents).uniq).to eq([ 0 ])
    expect(report.savings_rate).to be_nil
  end

  it "totales del año, con lo conciliado o pendiente y sin lo de otros años" do
    movement(250_000, Date.new(2027, 1, 28), category: salary)
    movement(250_000, Date.new(2027, 2, 27), category: salary, status: "pending")
    movement(-30_000, Date.new(2027, 1, 5), category: groceries)
    movement(-20_000, Date.new(2027, 2, 5), category: clothes)
    movement(-9_000, Date.new(2027, 3, 5), category: clothes, status: "scheduled")
    movement(-5_000, Date.new(2026, 12, 31), category: groceries)
    movement(-5_000, Date.new(2028, 1, 1), category: groceries)

    expect(report).to have_attributes(income_cents: 500_000, expense_cents: 50_000, balance_cents: 450_000, savings_rate: 90)
  end

  it "ingresos, gastos y balance acumulado de cada mes; los meses sin datos, a cero" do
    movement(250_000, Date.new(2027, 1, 28), category: salary)
    movement(-30_000, Date.new(2027, 1, 5), category: groceries)
    movement(-260_000, Date.new(2027, 3, 5), category: clothes)
    movement(2_000, Date.new(2027, 3, 9), category: clothes)

    january, february, march = report.months.first(3)
    expect(january).to have_attributes(income_cents: 250_000, expense_cents: 30_000, balance_cents: 220_000, cumulative_balance_cents: 220_000)
    expect(february).to have_attributes(income_cents: 0, expense_cents: 0, cumulative_balance_cents: 220_000)
    expect(march).to have_attributes(expense_cents: 258_000, cumulative_balance_cents: -38_000)
    expect(report.months.last.cumulative_balance_cents).to eq(-38_000)
  end

  it "top categorías del año por grupo de informe" do
    movement(-30_000, Date.new(2027, 1, 5), category: groceries)
    movement(-12_000, Date.new(2027, 6, 5), category: clothes)
    movement(-40_000, Date.new(2027, 9, 5), category: clothes)

    expect(report.expense_groups.map { |group| [ group.report_group, group.cents ] }).to eq([ [ "lifestyle", 52_000 ], [ "essentials", 30_000 ] ])
  end

  it "otra moneda fuera con aviso; transferencias y ajustes fuera de ingresos y gastos" do
    movement(-2_000, Date.new(2027, 4, 1), category: groceries)
    movement(300_000, Date.new(2027, 4, 1), category: salary, account: usd)
    movement(-1_460, Date.new(2027, 4, 2), adjustment: true)
    Transfer.record!(household: household, from: checking, to: savings, amount_cents: 30_000, date: Date.new(2027, 4, 3))

    expect(report).to have_attributes(income_cents: 0, expense_cents: 2_000, adjustments_cents: -1_460, savings_cents: 30_000)
    expect(report.other_currencies).to eq("USD" => { income: 300_000, expense: 0 })
  end

  it "con 3 consultas, por muchos meses que tenga" do
    12.times { |index| movement(-1_000, Date.new(2027, index + 1, 3), category: groceries) }

    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      fresh = described_class.new(household, 2027)
      fresh.months
      fresh.expense_groups
      fresh.income_rows
      fresh.savings_cents
      fresh.other_currencies
    end
    expect(count).to eq(3)
  end
end
