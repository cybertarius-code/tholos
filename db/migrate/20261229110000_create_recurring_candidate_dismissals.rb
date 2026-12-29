# Cargos que se repiten y el usuario no quiere como pago recurrente (PRD-F6 §5,
# US-0609). Con el importe: dos suscripciones pueden tener el mismo beneficiario.
class CreateRecurringCandidateDismissals < ActiveRecord::Migration[8.1]
  def change
    create_table :recurring_candidate_dismissals do |t|
      t.references :household, null: false, foreign_key: true, index: false
      # El beneficiario normalizado (RecurringPayments::Candidates.key_for)
      t.string :payee_key, null: false
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_index :recurring_candidate_dismissals, [ :household_id, :payee_key, :amount_cents ], unique: true,
      name: "index_recurring_candidate_dismissals_once"
    add_check_constraint :recurring_candidate_dismissals, "amount_cents > 0", name: "recurring_candidate_dismissals_importe_positivo"
  end
end
