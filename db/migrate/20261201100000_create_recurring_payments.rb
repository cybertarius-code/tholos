# Pagos recurrentes (PRD-F2 §5, US-0201): gasto, ingreso o transferencia con
# frecuencia. La antelación con la que se generan es global, en el hogar
# (PRD-F2 §11), así que aquí no hay columna propia.
class CreateRecurringPayments < ActiveRecord::Migration[8.1]
  FLOWS = %w[ expense income transfer ].freeze
  KINDS = %w[ bill subscription ].freeze
  INTERVAL_UNITS = %w[ week month year ].freeze
  STATUSES = %w[ active paused cancelled ].freeze
  PRIORITIES = %w[ essential replaceable cancel_soon cancel_now trial ].freeze

  def change
    create_table :recurring_payments do |t|
      t.bigint :household_id, null: false
      t.bigint :account_id, null: false
      t.bigint :to_account_id
      t.bigint :category_id
      t.string :flow, null: false
      t.string :name, null: false
      t.string :kind
      t.bigint :amount_cents, null: false
      t.string :currency, limit: 3, null: false
      t.string :interval_unit, null: false
      t.integer :interval_count, null: false, default: 1
      t.date :starts_on, null: false
      t.date :ends_on
      t.date :next_due_on, null: false
      t.string :status, null: false, default: "active"
      t.string :priority
      t.date :trial_ends_on
      t.text :notes
      t.timestamps
    end

    add_index :recurring_payments, [ :household_id, :status, :next_due_on ]
    add_index :recurring_payments, :account_id
    add_index :recurring_payments, :to_account_id
    add_index :recurring_payments, :category_id

    add_foreign_key :recurring_payments, :households
    # Cuentas y categoría del mismo hogar; moneda = la de la cuenta (como transactions)
    add_foreign_key :recurring_payments, :accounts, column: [ :account_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :restrict, name: "recurring_payments_account_household_fk"
    add_foreign_key :recurring_payments, :accounts, column: [ :account_id, :currency ],
      primary_key: [ :id, :currency ], on_delete: :restrict, name: "recurring_payments_account_currency_fk"
    # El destino, de la misma moneda que el origen (sin conversión hasta F6)
    add_foreign_key :recurring_payments, :accounts, column: [ :to_account_id, :currency ],
      primary_key: [ :id, :currency ], on_delete: :restrict, name: "recurring_payments_to_account_currency_fk"
    add_foreign_key :recurring_payments, :accounts, column: [ :to_account_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :restrict, name: "recurring_payments_to_account_household_fk"
    add_foreign_key :recurring_payments, :categories, column: [ :category_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :restrict, name: "recurring_payments_category_household_fk"

    add_check_constraint :recurring_payments, in_list(:flow, FLOWS), name: "recurring_payments_flow_check"
    add_check_constraint :recurring_payments, "kind IS NULL OR #{in_list(:kind, KINDS)}", name: "recurring_payments_kind_check"
    add_check_constraint :recurring_payments, in_list(:interval_unit, INTERVAL_UNITS), name: "recurring_payments_interval_unit_check"
    add_check_constraint :recurring_payments, in_list(:status, STATUSES), name: "recurring_payments_status_check"
    add_check_constraint :recurring_payments, "priority IS NULL OR #{in_list(:priority, PRIORITIES)}",
      name: "recurring_payments_priority_check"
    add_check_constraint :recurring_payments, "amount_cents > 0", name: "recurring_payments_importe_positivo"
    add_check_constraint :recurring_payments, "interval_count > 0", name: "recurring_payments_intervalo_positivo"
    add_check_constraint :recurring_payments, "ends_on IS NULL OR ends_on >= starts_on", name: "recurring_payments_fin_tras_inicio"
    # ADR-0014 C: una transferencia lleva destino, no lleva categoría y el
    # destino no es el origen; factura/suscripción solo en los gastos
    add_check_constraint :recurring_payments, "(flow = 'transfer') = (to_account_id IS NOT NULL)",
      name: "recurring_payments_transferencia_con_destino"
    add_check_constraint :recurring_payments, "flow <> 'transfer' OR category_id IS NULL",
      name: "recurring_payments_transferencia_sin_categoria"
    add_check_constraint :recurring_payments, "to_account_id IS NULL OR to_account_id <> account_id",
      name: "recurring_payments_destino_distinto"
    add_check_constraint :recurring_payments, "flow = 'expense' OR kind IS NULL",
      name: "recurring_payments_kind_solo_en_gastos"
  end

  private
    def in_list(column, values)
      "#{column} IN (#{values.map { |value| "'#{value}'" }.join(', ')})"
    end
end
