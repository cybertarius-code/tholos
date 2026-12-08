# Partidas por cuenta destino (US-0310, ADR-0014 B): el ahorro, la inversión y
# el pago de deuda son transferencias sin categoría, así que se presupuestan
# por la cuenta a la que van. Una partida lleva categoría o cuenta, nunca las
# dos ni ninguna.
class AddAccountToBudgetLines < ActiveRecord::Migration[8.1]
  def change
    add_reference :budget_lines, :account, foreign_key: true, index: true
    change_column_null :budget_lines, :category_id, true

    remove_index :budget_lines, [ :budget_id, :category_id ], unique: true
    add_index :budget_lines, [ :budget_id, :category_id ], unique: true, where: "category_id IS NOT NULL"
    add_index :budget_lines, [ :budget_id, :account_id ], unique: true, where: "account_id IS NOT NULL"

    add_check_constraint :budget_lines, "num_nonnulls(category_id, account_id) = 1", name: "budget_lines_categoria_o_cuenta"
  end
end
