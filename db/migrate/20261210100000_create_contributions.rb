# Aportaciones a una meta o hucha (PRD-F4 §5, US-0406): "dinero etiquetado",
# no mueven saldos. Con signo: negativa = retirada. Enlazada a un movimiento
# como mucho una vez; si se borra el movimiento, se borra su aportación.
class CreateContributions < ActiveRecord::Migration[8.1]
  def change
    create_table :contributions do |t|
      t.references :goal, null: false, foreign_key: true, index: false
      t.bigint :amount_cents, null: false
      t.date :date, null: false
      t.references :transaction, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.text :notes
      t.timestamps
    end

    add_index :contributions, [ :goal_id, :date ]
    add_check_constraint :contributions, "amount_cents <> 0", name: "contributions_importe_no_cero"
  end
end
