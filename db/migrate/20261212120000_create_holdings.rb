# Posiciones (PRD-F5 §5, US-0502): un valor en una cuenta. Hogar y moneda se
# guardan para que la BD exija que cuenta y valor sean del mismo hogar y de la
# misma moneda (PRD-F5 §10.2: sin cambio de divisa hasta F6).
class CreateHoldings < ActiveRecord::Migration[8.1]
  def change
    create_table :holdings do |t|
      t.references :household, null: false, foreign_key: true
      t.bigint :account_id, null: false
      t.bigint :security_id, null: false
      t.string :currency, limit: 3, null: false
      t.boolean :include_in_net_worth, null: false, default: true
      t.string :status, null: false, default: "open"
      t.timestamps
    end

    add_index :holdings, [ :account_id, :security_id ], unique: true
    add_index :holdings, :security_id

    add_foreign_key :holdings, :accounts, column: [ :account_id, :household_id ], primary_key: [ :id, :household_id ],
      on_delete: :restrict, name: "holdings_account_household_fk"
    add_foreign_key :holdings, :accounts, column: [ :account_id, :currency ], primary_key: [ :id, :currency ],
      on_delete: :restrict, name: "holdings_account_currency_fk"
    add_foreign_key :holdings, :securities, column: [ :security_id, :household_id ], primary_key: [ :id, :household_id ],
      on_delete: :restrict, name: "holdings_security_household_fk"
    add_foreign_key :holdings, :securities, column: [ :security_id, :currency ], primary_key: [ :id, :currency ],
      on_delete: :restrict, name: "holdings_security_currency_fk"

    add_check_constraint :holdings, "status IN ('open', 'closed')", name: "holdings_status_check"
  end
end
