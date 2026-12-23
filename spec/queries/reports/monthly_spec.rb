require "rails_helper"

# Informe mensual (US-0305)
RSpec.describe Reports::Monthly do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:visa) { create(:account, :credit_card, household: household, name: "Visa") }
  let(:usd) { create(:account, household: household, name: "USD", currency: "USD") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:clothes) { create(:category, household: household, name: "Ropa", report_group: "lifestyle") }
  let(:groceries) { create(:category, household: household, name: "Supermercado", report_group: "essentials") }
  let(:leisure) { create(:category, household: household, name: "Ocio", report_group: "lifestyle") }
  let(:cinema) { create(:category, household: household, name: "Cine", parent: leisure, report_group: nil) }
  let(:theatre) { create(:category, household: household, name: "Teatro", parent: leisure, report_group: nil) }
  let(:november) { Date.new(2026, 11, 1) }

  subject(:report) { described_class.new(household, november) }

  def movement(cents, category: nil, date: Date.new(2026, 11, 10), account: checking, **attributes)
    create(:transaction, account: account, category: category, amount_cents: cents, date: date, **attributes)
  end

  def transfer(from, to, cents, date: Date.new(2026, 11, 15), **options)
    Transfer.record!(household: household, from: from, to: to, amount_cents: cents, date: date, **options)
  end

  def row_for(rows, category)
    rows.flat_map { |row| [ row, *row.children ] }.find { |row| row.category == category && !row.general }
  end

  it "un mes sin movimientos sale vacío y a cero" do
    expect(report).to be_empty
    expect(report).to have_attributes(income_cents: 0, expense_cents: 0, balance_cents: 0, savings_rate: nil,
                                      savings_cents: 0, debt_payment_cents: 0, adjustments_cents: 0)
    expect(report.expense_groups).to be_empty
    expect(report.income_rows).to be_empty
  end

  it "ingresos, gastos, balance y tasa de ahorro con lo conciliado o pendiente del mes" do
    movement(250_000, category: salary)
    movement(-30_000, category: groceries)
    movement(-20_000, category: clothes, status: "pending")
    movement(-9_900, category: clothes, status: "scheduled")
    movement(-5_000, category: groceries, date: Date.new(2026, 10, 31))
    movement(-5_000, category: groceries, date: Date.new(2026, 12, 1))

    expect(report).to have_attributes(income_cents: 250_000, expense_cents: 50_000, balance_cents: 200_000, savings_rate: 80)
    expect(report).not_to be_empty
  end

  it "solo gastos: balance negativo y sin tasa de ahorro" do
    movement(-4_000, category: groceries)

    expect(report).to have_attributes(income_cents: 0, expense_cents: 4_000, balance_cents: -4_000, savings_rate: nil)
  end

  it "solo ingresos: tasa de ahorro del 100 %" do
    movement(100_000, category: salary)

    expect(report.savings_rate).to eq(100)
  end

  it "una devolución resta del gasto de su categoría y un ingreso negativo, de los ingresos (ADR-0014 H)" do
    movement(-6_000, category: clothes)
    movement(2_000, category: clothes)
    movement(250_000, category: salary)
    movement(-10_000, category: salary)

    expect(row_for(report.expense_rows, clothes).cents).to eq(4_000)
    expect(report).to have_attributes(expense_cents: 4_000, income_cents: 240_000)
  end

  it "sin categoría cuenta por su signo y sale como \"Sin categoría\"" do
    movement(-1_500)
    movement(3_000)

    expect(report.uncategorized_expense.cents).to eq(1_500)
    expect(report.income_rows.last).to have_attributes(category: nil, cents: 3_000)
    expect(report).to have_attributes(expense_cents: 1_500, income_cents: 3_000)
  end

  it "las hijas suman en su padre, con una fila \"(general)\" para lo apuntado en el padre" do
    movement(-1_200, category: cinema)
    movement(-3_000, category: theatre)
    movement(-800, category: leisure)

    row = report.expense_rows.find { |r| r.category == leisure }
    expect(row.cents).to eq(5_000)
    expect(row.children.map { |child| [ child.category.name, child.general, child.cents ] })
      .to eq([ [ "Teatro", false, 3_000 ], [ "Cine", false, 1_200 ], [ "Ocio", true, 800 ] ])
  end

  it "un padre sin hijas no lleva fila \"(general)\"" do
    movement(-2_000, category: groceries)

    expect(report.expense_rows.sole).to have_attributes(category: groceries, cents: 2_000, children: [])
  end

  it "agrupa los padres de gasto por grupo de informe, de más a menos" do
    movement(-30_000, category: groceries)
    movement(-6_000, category: clothes)
    movement(-1_200, category: cinema)

    groups = report.expense_groups
    expect(groups.map(&:report_group)).to eq(%w[ essentials lifestyle ])
    expect(groups.last.rows.map { |r| r.category.name }).to eq(%w[ Ropa Ocio ])
    expect(groups.last.cents).to eq(7_200)
  end

  it "deja fuera transferencias y ajustes, y enseña los ajustes en su línea" do
    movement(-2_000, category: groceries)
    transfer(checking, savings, 30_000)
    movement(-1_460, adjustment: true)

    expect(report).to have_attributes(expense_cents: 2_000, income_cents: 0, adjustments_cents: -1_460)
  end

  it "ahorro e inversión y pago de deuda: transferencias netas hacia esas cuentas" do
    transfer(checking, savings, 30_000)
    transfer(savings, checking, 5_000)
    transfer(checking, visa, 45_000)
    transfer(checking, savings, 9_000, status: :scheduled)

    expect(report).to have_attributes(savings_cents: 25_000, debt_payment_cents: 45_000)
  end

  it "otra moneda queda fuera, con su total para el aviso" do
    movement(-2_000, category: groceries)
    movement(300_000, category: salary, account: usd)
    movement(-1_200, category: groceries, account: usd)

    expect(report).to have_attributes(income_cents: 0, expense_cents: 2_000)
    expect(report.other_currencies).to eq("USD" => { income: 300_000, expense: 1_200 })
  end

  describe "movimientos en dólares, convertidos con el tipo de su día (US-0612)" do
    before do
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 9), rate: "1.0690")
      create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 20), rate: "1.1000")
    end

    it "la nómina de 2.000 $ a 1,0690 son 1.870,91 €, y el aviso dice cuánto hay en dólares" do
      movement(200_000, category: salary, account: usd, date: Date.new(2026, 11, 10))
      movement(-2_000, category: groceries)
      movement(-1_200, category: groceries, account: usd, date: Date.new(2026, 11, 21))

      # 12 $ a 1,1 = 10,91 €
      expect(report).to have_attributes(income_cents: 187_091, expense_cents: 2_000 + 1_091)
      expect(report.expense_rows.sole).to have_attributes(category: groceries, cents: 3_091)
      expect(report.converted_currencies).to eq("USD" => { income: 200_000, expense: 1_200 })
      expect(report.other_currencies).to be_empty
    end

    it "redondea cada movimiento antes de sumar" do
      # 0,50 $ son 46,77 → 47: tres suman 141, y juntos serían 140,32 → 140
      3.times { movement(-50, category: groceries, account: usd, date: Date.new(2026, 11, 10)) }

      expect(report.expense_cents).to eq(141)
    end

    it "una devolución en dólares resta del gasto" do
      movement(-10_690, category: groceries, account: usd, date: Date.new(2026, 11, 10))
      movement(1_069, category: groceries, account: usd, date: Date.new(2026, 11, 10))

      expect(report.expense_cents).to eq(9_000)
      expect(report.income_cents).to eq(0)
    end

    it "lo anterior al primer tipo queda fuera y sale en el aviso, no como cero" do
      movement(-5_000, category: groceries, account: usd, date: Date.new(2026, 11, 2))
      movement(-1_069, category: groceries, account: usd, date: Date.new(2026, 11, 10))

      expect(report.expense_cents).to eq(1_000)
      expect(report.other_currencies).to eq("USD" => { income: 0, expense: 5_000 })
      expect(report.converted_currencies).to eq("USD" => { income: 0, expense: 1_069 })
    end

    it "un mes solo en dólares no está vacío" do
      movement(-1_069, category: groceries, account: usd, date: Date.new(2026, 11, 10))

      expect(report).not_to be_empty
    end

    it "los ajustes y el ahorro en dólares también se convierten" do
      usd_savings = create(:account, household: household, name: "Ahorro USD", currency: "USD", kind: "savings")
      Transfer.record!(household: household, from: checking, to: usd_savings, amount_cents: 10_000, to_amount_cents: 10_690, date: Date.new(2026, 11, 10))
      movement(-2_138, adjustment: true, account: usd, date: Date.new(2026, 11, 10))

      expect(report).to have_attributes(savings_cents: 10_000, adjustments_cents: -2_000, expense_cents: 0)
    end
  end

  it "compara cada cifra con el mes anterior (importe y %)" do
    movement(-10_000, category: groceries, date: Date.new(2026, 10, 5))
    movement(-12_000, category: groceries)
    movement(200_000, category: salary)

    expect(report.variation(:expense_cents)).to have_attributes(cents: 2_000, percent: 20)
    expect(report.variation(:income_cents)).to have_attributes(cents: 200_000, percent: nil)
    expect(report.variation(:balance_cents)).to have_attributes(cents: 198_000, percent: 1_980)
  end

  it "categorías archivadas siguen contando" do
    movement(-2_500, category: clothes)
    clothes.update!(archived_at: Time.current)

    expect(report.expense_rows.sole).to have_attributes(category: clothes, cents: 2_500)
  end

  it "el informe de otro hogar no se mezcla" do
    other = create(:account)
    create(:transaction, account: other, amount_cents: -9_999, date: Date.new(2026, 11, 3))

    expect(report).to be_empty
  end

  it "hace un número fijo de consultas" do
    movement(-1_200, category: cinema)
    movement(250_000, category: salary)
    transfer(checking, savings, 30_000)

    queries = count_queries do
      fresh = described_class.new(household, november)
      fresh.expense_groups
      fresh.income_rows
      fresh.variation(:savings_cents)
      fresh.variation(:expense_cents)
      fresh.other_currencies
    end
    expect(queries).to be <= 5
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
