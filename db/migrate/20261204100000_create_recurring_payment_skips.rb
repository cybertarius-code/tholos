# Ocurrencias saltadas de un pago recurrente (US-0205): el job no las genera y
# los vencimientos no las muestran. Se borran con el pago (que solo se borra
# si no tiene movimientos, US-0207).
class CreateRecurringPaymentSkips < ActiveRecord::Migration[8.1]
  def change
    create_table :recurring_payment_skips do |t|
      t.references :recurring_payment, null: false, index: false,
        foreign_key: { on_delete: :cascade }
      t.date :date, null: false
      t.timestamps
    end

    add_index :recurring_payment_skips, [ :recurring_payment_id, :date ], unique: true
  end
end
