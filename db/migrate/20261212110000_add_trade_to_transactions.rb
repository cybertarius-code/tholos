# Movimiento de efectivo de una operación de inversión (PRD-F5 §10.1,
# ADR-0020): ni ingreso ni gasto, como transferencias y ajustes. Un
# movimiento sigue teniendo un solo tipo (ADR-0014 A).
class AddTradeToTransactions < ActiveRecord::Migration[8.1]
  def up
    add_column :transactions, :trade, :boolean, null: false, default: false
    remove_check_constraint :transactions, name: "transactions_un_solo_tipo"
    add_check_constraint :transactions,
      "num_nonnulls(transfer_id, NULLIF(adjustment, false), NULLIF(trade, false), category_id) <= 1",
      name: "transactions_un_solo_tipo"
  end

  def down
    remove_check_constraint :transactions, name: "transactions_un_solo_tipo"
    add_check_constraint :transactions, "num_nonnulls(transfer_id, NULLIF(adjustment, false), category_id) <= 1",
      name: "transactions_un_solo_tipo"
    remove_column :transactions, :trade
  end
end
