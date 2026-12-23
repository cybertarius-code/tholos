# Tipos de cambio de referencia del BCE (US-0606), tal como se publican:
# unidades de la moneda por 1 EUR. Global: no son de ningún hogar.
class CreateExchangeRates < ActiveRecord::Migration[8.1]
  def change
    create_table :exchange_rates do |t|
      t.string :currency, limit: 3, null: false
      t.date :date, null: false
      t.decimal :rate, precision: 18, scale: 8, null: false
      t.timestamps

      t.index %i[ currency date ], unique: true
      t.check_constraint "rate > 0", name: "exchange_rates_rate_positivo"
    end
  end
end
