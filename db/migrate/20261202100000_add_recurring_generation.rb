# Generación de movimientos programados (PRD-F2 §5, US-0203).
#
# - households.recurring_lead_days: con cuántos días de antelación se generan.
#   Global en el hogar (PRD-F2 §10), 7 por defecto.
# - transactions.recurring_payment_id: el pago que generó el movimiento. El
#   índice único (pago, fecha) hace idempotente el job, también con dos a la
#   vez. En una transferencia solo lo lleva el lado de salida.
class AddRecurringGeneration < ActiveRecord::Migration[8.1]
  def change
    add_column :households, :recurring_lead_days, :integer, null: false, default: 7
    add_check_constraint :households, "recurring_lead_days BETWEEN 0 AND 60", name: "households_antelacion_valida"

    add_column :transactions, :recurring_payment_id, :bigint
    add_foreign_key :transactions, :recurring_payments, on_delete: :restrict
    add_index :transactions, [ :recurring_payment_id, :date ], unique: true,
      where: "recurring_payment_id IS NOT NULL", name: "transactions_una_ocurrencia_por_fecha"
  end
end
