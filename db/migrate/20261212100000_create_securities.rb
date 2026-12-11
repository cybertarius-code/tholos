# Catálogo de valores (PRD-F5 §5, US-0501): acciones, ETF, fondos, bonos y
# cripto del hogar. La moneda del valor es la de sus posiciones, operaciones y
# precios. Símbolo e ISIN, únicos en el hogar cuando existen.
class CreateSecurities < ActiveRecord::Migration[8.1]
  def change
    create_table :securities do |t|
      t.references :household, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.string :symbol
      t.string :isin
      t.string :kind, null: false
      t.string :sector
      t.string :currency, limit: 3, null: false
      t.timestamps
    end

    add_index :securities, [ :household_id, :symbol ], unique: true, where: "symbol IS NOT NULL",
      name: "securities_symbol_unique"
    add_index :securities, [ :household_id, :isin ], unique: true, where: "isin IS NOT NULL",
      name: "securities_isin_unique"
    add_index :securities, [ :household_id, :name ]
    # Para las FK compuestas de las posiciones (US-0502): mismo hogar y misma moneda
    add_index :securities, [ :id, :household_id ], unique: true
    add_index :securities, [ :id, :currency ], unique: true

    add_check_constraint :securities, "kind IN ('stock', 'etf', 'mutual_fund', 'index_fund', 'bond', 'crypto')",
      name: "securities_kind_check"
  end
end
