# Reglas de categorización (PRD-F6 §5, US-0604): el concepto de una fila
# importada decide su categoría o la cuenta de una transferencia. Con columnas y
# claves foráneas, no con jsonb: una regla no puede apuntar a algo borrado.
class CreateCategorizationRules < ActiveRecord::Migration[8.1]
  def change
    create_table :categorization_rules do |t|
      t.bigint :household_id, null: false
      t.integer :position, null: false, default: 0
      t.string :pattern, null: false
      t.string :match, null: false, default: "contains"
      # Condiciones opcionales
      t.bigint :account_id
      t.string :direction
      t.bigint :min_cents
      t.bigint :max_cents
      # Lo que decide: una categoría, con su beneficiario, o una transferencia
      t.bigint :category_id
      t.bigint :counter_account_id
      t.string :payee
      t.boolean :enabled, null: false, default: true
      t.timestamps
    end

    add_index :categorization_rules, [ :household_id, :position ]
    add_index :categorization_rules, :account_id
    add_index :categorization_rules, :category_id
    add_index :categorization_rules, :counter_account_id
    add_foreign_key :categorization_rules, :households
    { accounts: :account_id, categories: :category_id }.each do |table, column|
      add_foreign_key :categorization_rules, table, column: [ column, :household_id ], primary_key: [ :id, :household_id ],
        on_delete: :cascade, name: "categorization_rules_#{column.to_s.delete_suffix("_id")}_household_fk"
    end
    add_foreign_key :categorization_rules, :accounts, column: [ :counter_account_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :cascade, name: "categorization_rules_counter_account_household_fk"

    add_check_constraint :categorization_rules, "match IN ('contains', 'starts_with')", name: "categorization_rules_match_check"
    add_check_constraint :categorization_rules, "direction IS NULL OR direction IN ('in', 'out')", name: "categorization_rules_direction_check"
    add_check_constraint :categorization_rules, "num_nonnulls(category_id, counter_account_id) = 1", name: "categorization_rules_un_destino"
    add_check_constraint :categorization_rules, "payee IS NULL OR category_id IS NOT NULL", name: "categorization_rules_beneficiario"
    add_check_constraint :categorization_rules, "min_cents >= 0 AND max_cents >= 0 AND min_cents <= max_cents",
      name: "categorization_rules_importes"

    # El beneficiario que pone la regla; el concepto del banco no cambia
    add_column :import_rows, :payee, :string
    add_reference :import_rows, :categorization_rule, foreign_key: { on_delete: :nullify }
  end
end
