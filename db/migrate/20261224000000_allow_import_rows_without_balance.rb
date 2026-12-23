# Bancos que no dan el saldo de cada movimiento (US-0601): en la huella va el
# número de aparición (ADR-0017 C). Cada fila tiene uno de los dos. No se puede
# deshacer mientras haya filas sin saldo.
class AllowImportRowsWithoutBalance < ActiveRecord::Migration[8.1]
  def change
    add_column :import_rows, :occurrence, :integer
    change_column_null :import_rows, :balance_cents, true
    add_check_constraint :import_rows, "num_nonnulls(balance_cents, occurrence) = 1", name: "import_rows_saldo_o_aparicion"
  end
end
