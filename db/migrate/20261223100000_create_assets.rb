# Bienes (PRD-F5 §5, US-0505): inmuebles, vehículos, tecnología… con su precio
# de compra y, si se financian, la cuenta de préstamo. Las FK compuestas exigen
# que el préstamo sea del mismo hogar y de la misma moneda que el bien: el neto
# del bien (valor + saldo del préstamo) no mezcla divisas.
class CreateAssets < ActiveRecord::Migration[8.1]
  def change
    create_table :assets do |t|
      t.references :household, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.string :category, null: false
      t.string :usage
      t.date :purchased_on
      t.bigint :purchase_price_cents
      t.string :currency, limit: 3, null: false
      t.bigint :loan_account_id
      t.boolean :include_in_net_worth, null: false, default: true
      t.text :notes
      t.timestamps
    end

    add_index :assets, [ :household_id, :name ]
    add_index :assets, :loan_account_id

    add_foreign_key :assets, :accounts, column: [ :loan_account_id, :household_id ], primary_key: [ :id, :household_id ],
      on_delete: :restrict, name: "assets_loan_household_fk"
    add_foreign_key :assets, :accounts, column: [ :loan_account_id, :currency ], primary_key: [ :id, :currency ],
      on_delete: :restrict, name: "assets_loan_currency_fk"

    add_check_constraint :assets, "category IN ('property', 'vehicle', 'tech', 'furniture', 'jewelry', 'other')",
      name: "assets_category_check"
    add_check_constraint :assets, "usage IN ('personal', 'productive', 'luxury')", name: "assets_usage_check"
    add_check_constraint :assets, "purchase_price_cents >= 0", name: "assets_precio_no_negativo"
  end
end
