# Valoraciones de un bien con fecha (PRD-F5 §5, US-0506): una por bien y día,
# en la moneda del bien.
class CreateValuations < ActiveRecord::Migration[8.1]
  def change
    create_table :valuations do |t|
      t.references :asset, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.date :date, null: false
      t.bigint :value_cents, null: false
      t.timestamps
    end

    # También sirve a la última valoración por bien (DISTINCT ON … ORDER BY date DESC)
    add_index :valuations, [ :asset_id, :date ], unique: true
    add_check_constraint :valuations, "value_cents >= 0", name: "valuations_valor_no_negativo"
  end
end
