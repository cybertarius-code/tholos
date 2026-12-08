require "rails_helper"

# Presupuesto de un mes (US-0301)
RSpec.describe Budget do
  let(:household) { create(:household) }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:cinema) { create(:category, household: household, name: "Cine", parent: leisure) }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }

  it "normaliza el mes a día 1 y copia la moneda base del hogar" do
    household.update!(base_currency: "EUR")
    budget = household.budgets.create!(month: Date.new(2026, 11, 17))

    expect(budget.month).to eq(Date.new(2026, 11, 1))
    expect(budget.currency).to eq("EUR")
    expect(budget.to_param).to eq("2026-11")
  end

  it "un presupuesto por hogar y mes, también si la BD lo tiene que rechazar" do
    household.budgets.create!(month: Date.new(2026, 11, 1))

    duplicate = household.budgets.new(month: Date.new(2026, 11, 20))
    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:month]).to be_present
    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(create(:household).budgets.new(month: Date.new(2026, 11, 1))).to be_valid
  end

  it "la BD exige el día 1" do
    budget = household.budgets.create!(month: Date.new(2026, 11, 1))
    # SQL directo: normalizes también se aplica a update_all
    sql = "UPDATE budgets SET month = '2026-11-02' WHERE id = #{budget.id}"
    expect { Budget.connection.execute(sql) }.to raise_error(ActiveRecord::StatementInvalid, /budgets_mes_en_dia_1/)
  end

  describe BudgetLine do
    let(:budget) { household.budgets.create!(month: Date.new(2026, 11, 1)) }

    it "guarda el importe escrito con coma decimal" do
      line = budget.lines.create!(category_id: groceries.id, amount_input: "1.234,56")
      expect(line.amount_cents).to eq(123_456)
    end

    it "una partida por categoría y presupuesto" do
      budget.lines.create!(category_id: groceries.id, amount_input: "300")
      duplicate = budget.lines.new(category_id: groceries.id, amount_input: "100")

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:category_id]).to be_present
    end

    it "solo categorías de gasto, activas, sin hijas y del hogar" do
      salary = create(:category, :income, household: household, name: "Nómina")
      archived = create(:category, :archived, household: household, name: "Vieja")
      foreign = create(:category, name: "Ajena")
      cinema

      { salary => :not_expense, archived => :archived, leisure => :has_children, foreign => :invalid }.each do |category, error|
        line = budget.lines.new(category_id: category.id, amount_input: "10")
        expect(line).not_to be_valid
        expect(line.errors.details[:category_id]).to include(error: error)
      end
      expect(budget.lines.new(category_id: cinema.id, amount_input: "10")).to be_valid
    end

    it "el importe no puede ser negativo ni faltar" do
      expect(budget.lines.new(category_id: groceries.id, amount_input: "-5")).not_to be_valid
      expect(budget.lines.new(category_id: groceries.id, amount_input: "")).not_to be_valid
      expect(budget.lines.new(category_id: groceries.id, amount_input: "0")).to be_valid
    end
  end

  describe "primera hija de una categoría con partidas (PRD-F3 §10)" do
    it "la partida del padre pasa a la hija nueva en todos los presupuestos" do
      november = household.budgets.create!(month: Date.new(2026, 11, 1))
      december = household.budgets.create!(month: Date.new(2026, 12, 1))
      november.lines.create!(category_id: leisure.id, amount_input: "100")
      december.lines.create!(category_id: leisure.id, amount_input: "120")

      child = household.categories.create!(name: "Cine", parent_id: leisure.id, color: "navy", icon: "tag")

      expect(child.moved_budget_lines).to eq(2)
      expect(BudgetLine.where(category_id: leisure.id)).to be_empty
      expect(BudgetLine.where(category_id: child.id).order(:amount_cents).pluck(:amount_cents)).to eq([ 10_000, 12_000 ])
    end

    it "una categoría que se mueve bajo un padre con partida suma la del padre a la suya" do
      november = household.budgets.create!(month: Date.new(2026, 11, 1))
      november.lines.create!(category_id: leisure.id, amount_input: "100")
      november.lines.create!(category_id: groceries.id, amount_input: "50")

      groceries.update!(parent_id: leisure.id, report_group: nil)

      expect(BudgetLine.where(budget_id: november.id).pluck(:category_id, :amount_cents)).to eq([ [ groceries.id, 15_000 ] ])
    end

    it "con una segunda hija no se toca nada" do
      cinema
      november = household.budgets.create!(month: Date.new(2026, 11, 1))
      november.lines.create!(category_id: cinema.id, amount_input: "40")

      second = household.categories.create!(name: "Teatro", parent_id: leisure.id, color: "navy", icon: "tag")
      expect(second.moved_budget_lines).to be_nil
      expect(BudgetLine.where(budget_id: november.id).pluck(:category_id)).to eq([ cinema.id ])
    end
  end
end
