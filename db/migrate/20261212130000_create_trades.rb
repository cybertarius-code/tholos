# Operaciones de compra y venta (PRD-F5 §5, US-0502). Se guarda el importe
# bruto del extracto (cantidad × precio) y la comisión; el precio unitario se
# deriva. Cada operación tiene su movimiento de efectivo en la cuenta
# (ADR-0020), salvo si el neto es cero.
class CreateTrades < ActiveRecord::Migration[8.1]
  def change
    create_table :trades do |t|
      t.references :holding, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.string :kind, null: false
      t.date :date, null: false
      t.decimal :quantity, precision: 20, scale: 8, null: false
      t.bigint :amount_cents, null: false
      t.bigint :fee_cents, null: false, default: 0
      t.references :transaction, foreign_key: { on_delete: :restrict }, index: { unique: true }
      t.text :notes
      t.timestamps
    end

    add_index :trades, [ :holding_id, :date, :id ]

    add_check_constraint :trades, "kind IN ('buy', 'sell')", name: "trades_kind_check"
    add_check_constraint :trades, "quantity > 0", name: "trades_cantidad_positiva"
    add_check_constraint :trades, "amount_cents >= 0", name: "trades_importe_no_negativo"
    add_check_constraint :trades, "fee_cents >= 0", name: "trades_comision_no_negativa"
  end
end
