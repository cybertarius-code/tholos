require "rails_helper"

# Presupuestar el ahorro y el pago de deuda (US-0310, ADR-0014 B)
RSpec.describe BudgetLine, "por cuenta destino" do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000) }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:visa) { create(:account, :credit_card, household: household, name: "Visa") }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:budget) { household.budgets.create!(month: Date.new(2027, 1, 1)) }

  def transfer(from, to, cents, date: Date.new(2027, 1, 10), **options)
    Transfer.record!(household: household, from: from, to: to, amount_cents: cents, date: date, **options)
  end

  it "guarda la partida con la cuenta y sin categoría" do
    line = budget.lines.create!(account_id: savings.id, amount_input: "300")
    expect(line).to have_attributes(account_id: savings.id, category_id: nil, amount_cents: 30_000)
  end

  it "categoría o cuenta, nunca las dos ni ninguna, también en la BD" do
    both = budget.lines.new(account_id: savings.id, category_id: groceries.id, amount_input: "1")
    neither = budget.lines.new(amount_input: "1")
    expect(both).not_to be_valid
    expect(neither).not_to be_valid

    sql = "INSERT INTO budget_lines (budget_id, amount_cents, created_at, updated_at) VALUES (#{budget.id}, 100, now(), now())"
    expect { BudgetLine.connection.execute(sql) }.to raise_error(ActiveRecord::StatementInvalid, /budget_lines_categoria_o_cuenta/)
  end

  it "solo cuentas de ahorro, inversión o deuda, abiertas, del hogar y en la moneda del presupuesto" do
    closed = create(:account, :closed, household: household, name: "Vieja", kind: "savings")
    usd = create(:account, household: household, name: "USD ahorro", kind: "savings", currency: "USD")
    foreign = create(:account, name: "Ajena", kind: "savings")

    { checking => :wrong_kind, closed => :closed, usd => :currency_mismatch, foreign => :invalid }.each do |account, error|
      line = budget.lines.new(account_id: account.id, amount_input: "10")
      expect(line).not_to be_valid
      expect(line.errors.details[:account_id]).to include(error: error)
    end
    expect(budget.lines.new(account_id: visa.id, amount_input: "10")).to be_valid
  end

  it "una partida por cuenta y presupuesto" do
    budget.lines.create!(account_id: savings.id, amount_input: "300")
    expect(budget.lines.new(account_id: savings.id, amount_input: "100")).not_to be_valid
  end

  describe "real" do
    before do
      budget.lines.create!(account_id: savings.id, amount_input: "300")
      budget.lines.create!(account_id: visa.id, amount_input: "500")
    end

    def row_for(account)
      BudgetOverview.new(budget).account_rows.find { |row| row.account == account }
    end

    it "200 € de 300 € al ahorro: 67 % y en rango" do
      transfer(checking, savings, 20_000)

      row = row_for(savings)
      expect(row).to have_attributes(actual_cents: 20_000, remaining_cents: 10_000, state: "on_track")
      expect(row.percent.round).to eq(67)
    end

    it "sacar del ahorro resta; lo programado y otros meses no cuentan" do
      transfer(checking, savings, 30_000)
      transfer(savings, checking, 5_000, date: Date.new(2027, 1, 20))
      transfer(checking, savings, 9_000, status: :scheduled)
      transfer(checking, savings, 7_000, date: Date.new(2026, 12, 31))

      expect(row_for(savings).actual_cents).to eq(25_000)
    end

    it "el pago de la tarjeta cuenta lo transferido, no las compras con ella" do
      transfer(checking, visa, 45_000)
      create(:transaction, account: visa, category: groceries, amount_cents: -6_000, date: Date.new(2027, 1, 12))

      expect(row_for(visa)).to have_attributes(actual_cents: 45_000, state: "warning")
    end

    it "no suma al gasto presupuestado" do
      budget.lines.create!(category_id: groceries.id, amount_input: "200")
      expect(BudgetOverview.new(budget).budgeted_cents).to eq(20_000)
    end
  end

  it "la copia del mes anterior incluye estas partidas y omite las de cuentas cerradas" do
    december = household.budgets.create!(month: Date.new(2026, 12, 1))
    december.lines.create!(account_id: savings.id, amount_input: "300")
    december.lines.create!(account_id: visa.id, amount_input: "500")
    visa.update_columns(status: "closed")

    result = budget.copy_from_previous!
    expect(result.copied).to eq(1)
    expect(result.skipped).to eq([ "Visa" ])
    expect(BudgetLine.where(budget_id: budget.id).pluck(:account_id)).to eq([ savings.id ])
  end
end
