# Presupuesto mensual (PRD-F3 §5, US-0301): un presupuesto por hogar y mes,
# siempre en día 1 y en la moneda base del hogar. Las partidas son por
# categoría de gasto sin hijas (ADR-0015); las de cuenta destino llegan con
# US-0310. budget_lines no lleva household_id: el hogar de la categoría se
# valida en BudgetLine.
class CreateBudgets < ActiveRecord::Migration[8.1]
  def change
    create_table :budgets do |t|
      t.references :household, null: false, foreign_key: true, index: false
      t.date :month, null: false
      t.bigint :income_goal_cents
      t.string :currency, limit: 3, null: false
      t.text :notes
      t.timestamps
    end

    add_index :budgets, [ :household_id, :month ], unique: true
    add_check_constraint :budgets, "EXTRACT(DAY FROM month) = 1", name: "budgets_mes_en_dia_1"
    add_check_constraint :budgets, "income_goal_cents IS NULL OR income_goal_cents >= 0",
      name: "budgets_objetivo_no_negativo"

    create_table :budget_lines do |t|
      t.references :budget, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :category, null: false, foreign_key: true
      t.bigint :amount_cents, null: false
      t.timestamps
    end

    add_index :budget_lines, [ :budget_id, :category_id ], unique: true
    add_check_constraint :budget_lines, "amount_cents >= 0", name: "budget_lines_importe_no_negativo"
  end
end
