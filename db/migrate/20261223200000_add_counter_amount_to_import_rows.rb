# US-0611: una fila puede ser una transferencia a/desde una cuenta de otra
# moneda; el importe en esa cuenta no viene en el extracto y se pide a mano.
class AddCounterAmountToImportRows < ActiveRecord::Migration[8.1]
  def change
    add_column :import_rows, :counter_amount_cents, :bigint
    add_check_constraint :import_rows,
      "counter_amount_cents IS NULL OR (counter_account_id IS NOT NULL AND counter_amount_cents > 0)",
      name: "import_rows_importe_en_la_otra_cuenta"
  end
end
