# Metas y huchas (PRD-F4 §5, US-0401): una hucha es una meta de tipo
# sinking_fund que avanza con aportaciones; no hay tabla aparte. La dirección
# se deriva del tipo (debt_payoff amortiza, el resto acumula). La moneda es la
# de la cuenta vinculada o la base del hogar.
class CreateGoals < ActiveRecord::Migration[8.1]
  KINDS = %w[ savings debt_payoff sinking_fund other ].freeze
  DIRECTIONS = %w[ build_up pay_down ].freeze
  PROGRESS_SOURCES = %w[ account contributions ].freeze
  PRIORITIES = %w[ high medium low ].freeze
  STATUSES = %w[ active paused completed archived ].freeze

  def change
    create_table :goals do |t|
      t.bigint :household_id, null: false
      t.string :name, null: false
      t.string :kind, null: false
      t.string :direction, null: false
      t.bigint :target_cents, null: false
      t.bigint :starting_cents, null: false, default: 0
      t.string :currency, limit: 3, null: false
      t.string :progress_source, null: false
      t.bigint :account_id
      t.string :priority
      t.date :starts_on
      t.date :target_on
      t.string :status, null: false, default: "active"
      t.text :notes
      t.timestamps
    end

    add_index :goals, [ :household_id, :status ]
    add_index :goals, :account_id

    add_foreign_key :goals, :households
    # Cuenta del mismo hogar y la meta en su moneda (como recurring_payments)
    add_foreign_key :goals, :accounts, column: [ :account_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :restrict, name: "goals_account_household_fk"
    add_foreign_key :goals, :accounts, column: [ :account_id, :currency ],
      primary_key: [ :id, :currency ], on_delete: :restrict, name: "goals_account_currency_fk"

    add_check_constraint :goals, in_list(:kind, KINDS), name: "goals_kind_check"
    add_check_constraint :goals, in_list(:direction, DIRECTIONS), name: "goals_direction_check"
    add_check_constraint :goals, in_list(:progress_source, PROGRESS_SOURCES), name: "goals_progress_source_check"
    add_check_constraint :goals, "priority IS NULL OR #{in_list(:priority, PRIORITIES)}", name: "goals_priority_check"
    add_check_constraint :goals, in_list(:status, STATUSES), name: "goals_status_check"
    add_check_constraint :goals, "target_cents > 0", name: "goals_objetivo_positivo"
    add_check_constraint :goals, "starting_cents >= 0", name: "goals_inicial_no_negativo"
    add_check_constraint :goals, "progress_source <> 'account' OR account_id IS NOT NULL", name: "goals_fuente_cuenta_con_cuenta"
    add_check_constraint :goals, "progress_source = 'account' OR account_id IS NULL", name: "goals_cuenta_solo_con_fuente_cuenta"
    add_check_constraint :goals, "(kind = 'debt_payoff') = (direction = 'pay_down')", name: "goals_direccion_del_tipo"
    add_check_constraint :goals, "kind <> 'sinking_fund' OR progress_source = 'contributions'", name: "goals_hucha_con_aportaciones"
    add_check_constraint :goals, "target_on IS NULL OR starts_on IS NULL OR target_on >= starts_on", name: "goals_fin_tras_inicio"
  end

  private
    def in_list(column, values)
      "#{column} IN (#{values.map { |value| "'#{value}'" }.join(', ')})"
    end
end
