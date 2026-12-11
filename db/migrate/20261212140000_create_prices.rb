# Precios de un valor con fecha (PRD-F5 §5, US-0504): uno por valor y día, en
# la moneda del valor. Manuales hasta las cotizaciones automáticas (F6).
class CreatePrices < ActiveRecord::Migration[8.1]
  def change
    create_table :prices do |t|
      t.references :security, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.date :date, null: false
      t.bigint :price_cents, null: false
      t.string :source, null: false, default: "manual"
      t.timestamps
    end

    # También sirve al último precio por valor (DISTINCT ON … ORDER BY date DESC)
    add_index :prices, [ :security_id, :date ], unique: true
    add_check_constraint :prices, "price_cents >= 0", name: "prices_precio_no_negativo"
    add_check_constraint :prices, "source IN ('manual')", name: "prices_source_check"
  end
end
