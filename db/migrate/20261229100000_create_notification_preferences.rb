# Avisos por email (PRD-F6 §5, US-0608): qué quiere recibir cada usuario de cada
# hogar, y qué se le ha enviado ya, para no repetir. Sin fila = apagado.
class CreateNotificationPreferences < ActiveRecord::Migration[8.1]
  KINDS = %w[ upcoming_payment budget_exceeded goal_behind weekly_summary ].freeze

  def change
    kinds = KINDS.map { |kind| "'#{kind}'" }.join(", ")

    create_table :notification_preferences do |t|
      t.bigint :user_id, null: false
      t.bigint :household_id, null: false
      t.string :kind, null: false
      t.boolean :enabled, null: false, default: false
      # Solo en los vencimientos: con cuántos días de antelación
      t.integer :days_before
      t.timestamps
    end
    add_index :notification_preferences, [ :user_id, :household_id, :kind ], unique: true, name: "index_notification_preferences_once"
    add_index :notification_preferences, :household_id
    # A la membresía: quien deja el hogar deja de recibir sus avisos
    add_foreign_key :notification_preferences, :memberships, column: [ :user_id, :household_id ],
      primary_key: [ :user_id, :household_id ], on_delete: :cascade, name: "notification_preferences_membership_fk"
    add_check_constraint :notification_preferences, "kind IN (#{kinds})", name: "notification_preferences_kind_check"
    add_check_constraint :notification_preferences, "(kind = 'upcoming_payment') = (days_before IS NOT NULL)",
      name: "notification_preferences_antelacion_solo_vencimientos"
    add_check_constraint :notification_preferences, "days_before BETWEEN 0 AND 30", name: "notification_preferences_antelacion"

    create_table :alert_deliveries do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :kind, null: false
      # Lo avisado (pago, partida, meta u hogar) y su fecha o periodo
      t.string :subject_type, null: false
      t.bigint :subject_id, null: false
      t.date :period, null: false
      t.datetime :created_at, null: false
    end
    add_index :alert_deliveries, [ :user_id, :kind, :subject_type, :subject_id, :period ], unique: true,
      name: "index_alert_deliveries_once"
    add_check_constraint :alert_deliveries, "kind IN (#{kinds})", name: "alert_deliveries_kind_check"
  end
end
