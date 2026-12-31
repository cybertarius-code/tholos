# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_31_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "accounts", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.string "kind", null: false
    t.string "currency", limit: 3, null: false
    t.bigint "opening_balance_cents", default: 0, null: false
    t.date "opening_date", null: false
    t.string "status", default: "open", null: false
    t.boolean "include_in_net_worth", default: true, null: false
    t.text "notes"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "status"], name: "index_accounts_on_household_id_and_status"
    t.index ["id", "currency"], name: "index_accounts_on_id_and_currency", unique: true
    t.index ["id", "household_id"], name: "index_accounts_on_id_and_household_id", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['checking'::character varying, 'savings'::character varying, 'cash'::character varying, 'ewallet'::character varying, 'credit_card'::character varying, 'loan'::character varying, 'investment'::character varying, 'other'::character varying]::text[])", name: "accounts_kind_check"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying, 'closed'::character varying]::text[])", name: "accounts_status_check"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "alert_deliveries", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "kind", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.date "period", null: false
    t.datetime "created_at", null: false
    t.index ["user_id", "kind", "subject_type", "subject_id", "period"], name: "index_alert_deliveries_once", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['upcoming_payment'::character varying, 'budget_exceeded'::character varying, 'goal_behind'::character varying, 'weekly_summary'::character varying]::text[])", name: "alert_deliveries_kind_check"
  end

  create_table "assets", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.string "category", null: false
    t.string "usage"
    t.date "purchased_on"
    t.bigint "purchase_price_cents"
    t.string "currency", limit: 3, null: false
    t.bigint "loan_account_id"
    t.boolean "include_in_net_worth", default: true, null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "name"], name: "index_assets_on_household_id_and_name"
    t.index ["loan_account_id"], name: "index_assets_on_loan_account_id"
    t.check_constraint "category::text = ANY (ARRAY['property'::character varying, 'vehicle'::character varying, 'tech'::character varying, 'furniture'::character varying, 'jewelry'::character varying, 'other'::character varying]::text[])", name: "assets_category_check"
    t.check_constraint "purchase_price_cents >= 0", name: "assets_precio_no_negativo"
    t.check_constraint "usage::text = ANY (ARRAY['personal'::character varying, 'productive'::character varying, 'luxury'::character varying]::text[])", name: "assets_usage_check"
  end

  create_table "budget_lines", force: :cascade do |t|
    t.bigint "budget_id", null: false
    t.bigint "category_id"
    t.bigint "amount_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "account_id"
    t.index ["account_id"], name: "index_budget_lines_on_account_id"
    t.index ["budget_id", "account_id"], name: "index_budget_lines_on_budget_id_and_account_id", unique: true, where: "(account_id IS NOT NULL)"
    t.index ["budget_id", "category_id"], name: "index_budget_lines_on_budget_id_and_category_id", unique: true, where: "(category_id IS NOT NULL)"
    t.index ["category_id"], name: "index_budget_lines_on_category_id"
    t.check_constraint "amount_cents >= 0", name: "budget_lines_importe_no_negativo"
    t.check_constraint "num_nonnulls(category_id, account_id) = 1", name: "budget_lines_categoria_o_cuenta"
  end

  create_table "budgets", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.date "month", null: false
    t.bigint "income_goal_cents"
    t.string "currency", limit: 3, null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "month"], name: "index_budgets_on_household_id_and_month", unique: true
    t.check_constraint "EXTRACT(day FROM month) = 1::numeric", name: "budgets_mes_en_dia_1"
    t.check_constraint "income_goal_cents IS NULL OR income_goal_cents >= 0", name: "budgets_objetivo_no_negativo"
  end

  create_table "categories", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "parent_id"
    t.string "name", null: false
    t.string "kind", null: false
    t.string "report_group"
    t.string "color", null: false
    t.string "icon", null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "household_id, parent_id, lower((name)::text)", name: "index_categories_on_household_parent_lower_name", unique: true, nulls_not_distinct: true
    t.index ["household_id", "kind", "position"], name: "index_categories_on_household_id_and_kind_and_position"
    t.index ["id", "household_id"], name: "index_categories_on_id_and_household_id", unique: true
    t.index ["id", "kind"], name: "index_categories_on_id_and_kind", unique: true
    t.index ["parent_id"], name: "index_categories_on_parent_id"
    t.check_constraint "kind::text = ANY (ARRAY['expense'::character varying, 'income'::character varying]::text[])", name: "categories_kind_check"
    t.check_constraint "parent_id IS NULL OR report_group IS NULL", name: "categories_report_group_only_on_parents"
    t.check_constraint "report_group IS NULL OR (report_group::text = ANY (ARRAY['essentials'::character varying, 'lifestyle'::character varying, 'growth'::character varying, 'work'::character varying, 'finance'::character varying, 'other'::character varying]::text[]))", name: "categories_report_group_check"
  end

  create_table "categorization_rules", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.integer "position", default: 0, null: false
    t.string "pattern", null: false
    t.string "match", default: "contains", null: false
    t.bigint "account_id"
    t.string "direction"
    t.bigint "min_cents"
    t.bigint "max_cents"
    t.bigint "category_id"
    t.bigint "counter_account_id"
    t.string "payee"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_categorization_rules_on_account_id"
    t.index ["category_id"], name: "index_categorization_rules_on_category_id"
    t.index ["counter_account_id"], name: "index_categorization_rules_on_counter_account_id"
    t.index ["household_id", "position"], name: "index_categorization_rules_on_household_id_and_position"
    t.check_constraint "direction IS NULL OR (direction::text = ANY (ARRAY['in'::character varying, 'out'::character varying]::text[]))", name: "categorization_rules_direction_check"
    t.check_constraint "match::text = ANY (ARRAY['contains'::character varying, 'starts_with'::character varying]::text[])", name: "categorization_rules_match_check"
    t.check_constraint "min_cents >= 0 AND max_cents >= 0 AND min_cents <= max_cents", name: "categorization_rules_importes"
    t.check_constraint "num_nonnulls(category_id, counter_account_id) = 1", name: "categorization_rules_un_destino"
    t.check_constraint "payee IS NULL OR category_id IS NOT NULL", name: "categorization_rules_beneficiario"
  end

  create_table "contributions", force: :cascade do |t|
    t.bigint "goal_id", null: false
    t.bigint "amount_cents", null: false
    t.date "date", null: false
    t.bigint "transaction_id"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["goal_id", "date"], name: "index_contributions_on_goal_id_and_date"
    t.index ["transaction_id"], name: "index_contributions_on_transaction_id", unique: true
    t.check_constraint "amount_cents <> 0", name: "contributions_importe_no_cero"
  end

  create_table "exchange_rates", force: :cascade do |t|
    t.string "currency", limit: 3, null: false
    t.date "date", null: false
    t.decimal "rate", precision: 18, scale: 8, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["currency", "date"], name: "index_exchange_rates_on_currency_and_date", unique: true
    t.check_constraint "rate > 0::numeric", name: "exchange_rates_rate_positivo"
  end

  create_table "goal_tasks", force: :cascade do |t|
    t.bigint "goal_id", null: false
    t.string "name", null: false
    t.string "kind", default: "one_time", null: false
    t.date "due_on"
    t.string "status", default: "todo", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["goal_id"], name: "index_goal_tasks_on_goal_id"
    t.check_constraint "kind::text = ANY (ARRAY['one_time'::character varying, 'recurring'::character varying]::text[])", name: "goal_tasks_kind_check"
    t.check_constraint "status::text = ANY (ARRAY['todo'::character varying, 'done'::character varying, 'discarded'::character varying]::text[])", name: "goal_tasks_status_check"
  end

  create_table "goals", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.string "kind", null: false
    t.string "direction", null: false
    t.bigint "target_cents", null: false
    t.bigint "starting_cents", default: 0, null: false
    t.string "currency", limit: 3, null: false
    t.string "progress_source", null: false
    t.bigint "account_id"
    t.string "priority"
    t.date "starts_on"
    t.date "target_on"
    t.string "status", default: "active", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_goals_on_account_id"
    t.index ["household_id", "status"], name: "index_goals_on_household_id_and_status"
    t.check_constraint "(kind::text = 'debt_payoff'::text) = (direction::text = 'pay_down'::text)", name: "goals_direccion_del_tipo"
    t.check_constraint "direction::text = ANY (ARRAY['build_up'::character varying, 'pay_down'::character varying]::text[])", name: "goals_direction_check"
    t.check_constraint "kind::text <> 'sinking_fund'::text OR progress_source::text = 'contributions'::text", name: "goals_hucha_con_aportaciones"
    t.check_constraint "kind::text = ANY (ARRAY['savings'::character varying, 'debt_payoff'::character varying, 'sinking_fund'::character varying, 'other'::character varying]::text[])", name: "goals_kind_check"
    t.check_constraint "priority IS NULL OR (priority::text = ANY (ARRAY['high'::character varying, 'medium'::character varying, 'low'::character varying]::text[]))", name: "goals_priority_check"
    t.check_constraint "progress_source::text <> 'account'::text OR account_id IS NOT NULL", name: "goals_fuente_cuenta_con_cuenta"
    t.check_constraint "progress_source::text = 'account'::text OR account_id IS NULL", name: "goals_cuenta_solo_con_fuente_cuenta"
    t.check_constraint "progress_source::text = ANY (ARRAY['account'::character varying, 'contributions'::character varying]::text[])", name: "goals_progress_source_check"
    t.check_constraint "starting_cents >= 0", name: "goals_inicial_no_negativo"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying, 'paused'::character varying, 'completed'::character varying, 'archived'::character varying]::text[])", name: "goals_status_check"
    t.check_constraint "target_cents > 0", name: "goals_objetivo_positivo"
    t.check_constraint "target_on IS NULL OR starts_on IS NULL OR target_on >= starts_on", name: "goals_fin_tras_inicio"
  end

  create_table "holdings", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "account_id", null: false
    t.bigint "security_id", null: false
    t.string "currency", limit: 3, null: false
    t.boolean "include_in_net_worth", default: true, null: false
    t.string "status", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "security_id"], name: "index_holdings_on_account_id_and_security_id", unique: true
    t.index ["household_id"], name: "index_holdings_on_household_id"
    t.index ["security_id"], name: "index_holdings_on_security_id"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying, 'closed'::character varying]::text[])", name: "holdings_status_check"
  end

  create_table "households", force: :cascade do |t|
    t.string "name", null: false
    t.string "base_currency", limit: 3, default: "EUR", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "recurring_lead_days", default: 7, null: false
    t.check_constraint "recurring_lead_days >= 0 AND recurring_lead_days <= 60", name: "households_antelacion_valida"
  end

  create_table "import_rows", force: :cascade do |t|
    t.bigint "import_id", null: false
    t.integer "line", null: false
    t.date "date", null: false
    t.string "concept", null: false
    t.bigint "amount_cents", null: false
    t.bigint "balance_cents"
    t.string "import_ref", null: false
    t.string "proposal", default: "none", null: false
    t.boolean "skipped", default: false, null: false
    t.bigint "category_id"
    t.text "commit_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "counter_account_id"
    t.bigint "matched_transaction_id"
    t.bigint "counter_amount_cents"
    t.string "bank_reference"
    t.string "payee"
    t.bigint "categorization_rule_id"
    t.integer "occurrence"
    t.index ["categorization_rule_id"], name: "index_import_rows_on_categorization_rule_id"
    t.index ["category_id"], name: "index_import_rows_on_category_id"
    t.index ["counter_account_id"], name: "index_import_rows_on_counter_account_id"
    t.index ["import_id", "line"], name: "index_import_rows_on_import_id_and_line", unique: true
    t.index ["matched_transaction_id"], name: "index_import_rows_on_matched_transaction_id"
    t.check_constraint "(skipped::integer + num_nonnulls(category_id, counter_account_id, matched_transaction_id)) <= 1", name: "import_rows_una_decision"
    t.check_constraint "counter_amount_cents IS NULL OR counter_account_id IS NOT NULL AND counter_amount_cents > 0", name: "import_rows_importe_en_la_otra_cuenta"
    t.check_constraint "num_nonnulls(balance_cents, occurrence) = 1", name: "import_rows_saldo_o_aparicion"
    t.check_constraint "proposal::text = ANY (ARRAY['none'::character varying, 'duplicate'::character varying, 'before_cutoff'::character varying, 'recorded'::character varying, 'transfer'::character varying, 'rule'::character varying]::text[])", name: "import_rows_proposal_check"
  end

  create_table "imports", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "account_id", null: false
    t.string "status", default: "staged", null: false
    t.string "filename"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_imports_on_account_id"
    t.index ["household_id"], name: "index_imports_on_household_id"
    t.check_constraint "status::text = ANY (ARRAY['staged'::character varying, 'confirmed'::character varying]::text[])", name: "imports_status_check"
  end

  create_table "memberships", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "household_id", null: false
    t.string "role", default: "owner", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "index_memberships_on_household_id"
    t.index ["user_id", "household_id"], name: "index_memberships_on_user_id_and_household_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "milestones", force: :cascade do |t|
    t.bigint "goal_id", null: false
    t.string "name", null: false
    t.date "due_on"
    t.string "status", default: "todo", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["goal_id"], name: "index_milestones_on_goal_id"
    t.check_constraint "status::text = ANY (ARRAY['todo'::character varying, 'done'::character varying, 'discarded'::character varying]::text[])", name: "milestones_status_check"
  end

  create_table "net_worth_lines", force: :cascade do |t|
    t.bigint "net_worth_snapshot_id", null: false
    t.string "item_type", null: false
    t.bigint "item_id", null: false
    t.string "label", null: false
    t.string "classification", null: false
    t.bigint "amount_cents", null: false
    t.index ["net_worth_snapshot_id"], name: "index_net_worth_lines_on_net_worth_snapshot_id"
    t.check_constraint "classification::text = ANY (ARRAY['cash'::character varying, 'investments'::character varying, 'assets'::character varying, 'liabilities'::character varying]::text[])", name: "net_worth_lines_classification_check"
    t.check_constraint "item_type::text = ANY (ARRAY['Account'::character varying, 'Holding'::character varying, 'Asset'::character varying]::text[])", name: "net_worth_lines_item_type_check"
  end

  create_table "net_worth_snapshots", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.date "date", null: false
    t.string "currency", limit: 3, null: false
    t.bigint "assets_cents", null: false
    t.bigint "liabilities_cents", null: false
    t.bigint "net_worth_cents", null: false
    t.string "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "date"], name: "index_net_worth_snapshots_on_household_id_and_date", unique: true
    t.check_constraint "assets_cents >= 0 AND liabilities_cents >= 0", name: "net_worth_snapshots_no_negativos"
    t.check_constraint "net_worth_cents = (assets_cents - liabilities_cents)", name: "net_worth_snapshots_neto_cuadra"
    t.check_constraint "source::text = ANY (ARRAY['auto'::character varying, 'manual'::character varying]::text[])", name: "net_worth_snapshots_source_check"
  end

  create_table "notification_preferences", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "household_id", null: false
    t.string "kind", null: false
    t.boolean "enabled", default: false, null: false
    t.integer "days_before"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "index_notification_preferences_on_household_id"
    t.index ["user_id", "household_id", "kind"], name: "index_notification_preferences_once", unique: true
    t.check_constraint "(kind::text = 'upcoming_payment'::text) = (days_before IS NOT NULL)", name: "notification_preferences_antelacion_solo_vencimientos"
    t.check_constraint "days_before >= 0 AND days_before <= 30", name: "notification_preferences_antelacion"
    t.check_constraint "kind::text = ANY (ARRAY['upcoming_payment'::character varying, 'budget_exceeded'::character varying, 'goal_behind'::character varying, 'weekly_summary'::character varying]::text[])", name: "notification_preferences_kind_check"
  end

  create_table "prices", force: :cascade do |t|
    t.bigint "security_id", null: false
    t.date "date", null: false
    t.bigint "price_cents", null: false
    t.string "source", default: "manual", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["security_id", "date"], name: "index_prices_on_security_id_and_date", unique: true
    t.check_constraint "price_cents >= 0", name: "prices_precio_no_negativo"
    t.check_constraint "source::text = 'manual'::text", name: "prices_source_check"
  end

  create_table "recurring_candidate_dismissals", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "payee_key", null: false
    t.bigint "amount_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "payee_key", "amount_cents"], name: "index_recurring_candidate_dismissals_once", unique: true
    t.check_constraint "amount_cents > 0", name: "recurring_candidate_dismissals_importe_positivo"
  end

  create_table "recurring_payment_skips", force: :cascade do |t|
    t.bigint "recurring_payment_id", null: false
    t.date "date", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["recurring_payment_id", "date"], name: "index_recurring_payment_skips_on_recurring_payment_id_and_date", unique: true
  end

  create_table "recurring_payments", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "account_id", null: false
    t.bigint "to_account_id"
    t.bigint "category_id"
    t.string "flow", null: false
    t.string "name", null: false
    t.string "kind"
    t.bigint "amount_cents", null: false
    t.string "currency", limit: 3, null: false
    t.string "interval_unit", null: false
    t.integer "interval_count", default: 1, null: false
    t.date "starts_on", null: false
    t.date "ends_on"
    t.date "next_due_on", null: false
    t.string "status", default: "active", null: false
    t.string "priority"
    t.date "trial_ends_on"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_recurring_payments_on_account_id"
    t.index ["category_id"], name: "index_recurring_payments_on_category_id"
    t.index ["household_id", "status", "next_due_on"], name: "idx_on_household_id_status_next_due_on_2597a74dbb"
    t.index ["to_account_id"], name: "index_recurring_payments_on_to_account_id"
    t.check_constraint "(flow::text = 'transfer'::text) = (to_account_id IS NOT NULL)", name: "recurring_payments_transferencia_con_destino"
    t.check_constraint "amount_cents > 0", name: "recurring_payments_importe_positivo"
    t.check_constraint "ends_on IS NULL OR ends_on >= starts_on", name: "recurring_payments_fin_tras_inicio"
    t.check_constraint "flow::text <> 'transfer'::text OR category_id IS NULL", name: "recurring_payments_transferencia_sin_categoria"
    t.check_constraint "flow::text = 'expense'::text OR kind IS NULL", name: "recurring_payments_kind_solo_en_gastos"
    t.check_constraint "flow::text = ANY (ARRAY['expense'::character varying, 'income'::character varying, 'transfer'::character varying]::text[])", name: "recurring_payments_flow_check"
    t.check_constraint "interval_count > 0", name: "recurring_payments_intervalo_positivo"
    t.check_constraint "interval_unit::text = ANY (ARRAY['week'::character varying, 'month'::character varying, 'year'::character varying]::text[])", name: "recurring_payments_interval_unit_check"
    t.check_constraint "kind IS NULL OR (kind::text = ANY (ARRAY['bill'::character varying, 'subscription'::character varying]::text[]))", name: "recurring_payments_kind_check"
    t.check_constraint "priority IS NULL OR (priority::text = ANY (ARRAY['essential'::character varying, 'replaceable'::character varying, 'cancel_soon'::character varying, 'cancel_now'::character varying, 'trial'::character varying]::text[]))", name: "recurring_payments_priority_check"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying, 'paused'::character varying, 'cancelled'::character varying]::text[])", name: "recurring_payments_status_check"
    t.check_constraint "to_account_id IS NULL OR to_account_id <> account_id", name: "recurring_payments_destino_distinto"
  end

  create_table "securities", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.string "symbol"
    t.string "isin"
    t.string "kind", null: false
    t.string "sector"
    t.string "currency", limit: 3, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "isin"], name: "securities_isin_unique", unique: true, where: "(isin IS NOT NULL)"
    t.index ["household_id", "name"], name: "index_securities_on_household_id_and_name"
    t.index ["household_id", "symbol"], name: "securities_symbol_unique", unique: true, where: "(symbol IS NOT NULL)"
    t.index ["id", "currency"], name: "index_securities_on_id_and_currency", unique: true
    t.index ["id", "household_id"], name: "index_securities_on_id_and_household_id", unique: true
    t.check_constraint "kind::text = ANY (ARRAY['stock'::character varying, 'etf'::character varying, 'mutual_fund'::character varying, 'index_fund'::character varying, 'bond'::character varying, 'crypto'::character varying]::text[])", name: "securities_kind_check"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "trades", force: :cascade do |t|
    t.bigint "holding_id", null: false
    t.string "kind", null: false
    t.date "date", null: false
    t.decimal "quantity", precision: 20, scale: 8, null: false
    t.bigint "amount_cents", null: false
    t.bigint "fee_cents", default: 0, null: false
    t.bigint "transaction_id"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["holding_id", "date", "id"], name: "index_trades_on_holding_id_and_date_and_id"
    t.index ["transaction_id"], name: "index_trades_on_transaction_id", unique: true
    t.check_constraint "amount_cents >= 0", name: "trades_importe_no_negativo"
    t.check_constraint "fee_cents >= 0", name: "trades_comision_no_negativa"
    t.check_constraint "kind::text = ANY (ARRAY['buy'::character varying, 'sell'::character varying]::text[])", name: "trades_kind_check"
    t.check_constraint "quantity > 0::numeric", name: "trades_cantidad_positiva"
  end

  create_table "transactions", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.bigint "account_id", null: false
    t.bigint "category_id"
    t.bigint "amount_cents", null: false
    t.string "currency", limit: 3, null: false
    t.date "date", null: false
    t.string "status", default: "cleared", null: false
    t.string "payee"
    t.text "notes"
    t.bigint "transfer_id"
    t.boolean "adjustment", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "import_ref"
    t.bigint "recurring_payment_id"
    t.boolean "trade", default: false, null: false
    t.index "transfer_id, ((amount_cents > 0))", name: "transactions_un_lado_por_signo", unique: true, where: "(transfer_id IS NOT NULL)"
    t.index ["account_id", "date"], name: "index_transactions_on_account_id_and_date"
    t.index ["category_id", "date"], name: "index_transactions_on_category_id_and_date"
    t.index ["household_id", "date"], name: "index_transactions_on_household_id_and_date"
    t.index ["import_ref"], name: "index_transactions_on_import_ref", unique: true
    t.index ["recurring_payment_id", "date"], name: "transactions_una_ocurrencia_por_fecha", unique: true, where: "(recurring_payment_id IS NOT NULL)"
    t.check_constraint "amount_cents <> 0", name: "transactions_importe_no_cero"
    t.check_constraint "num_nonnulls(transfer_id, NULLIF(adjustment, false), NULLIF(trade, false), category_id) <= 1", name: "transactions_un_solo_tipo"
    t.check_constraint "status::text = ANY (ARRAY['scheduled'::character varying, 'pending'::character varying, 'cleared'::character varying]::text[])", name: "transactions_status_check"
  end

  create_table "transfers", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id"], name: "index_transfers_on_household_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "otp_secret"
    t.datetime "otp_enabled_at"
    t.datetime "otp_last_used_at"
    t.string "otp_recovery_digests", default: [], null: false, array: true
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.check_constraint "otp_enabled_at IS NULL OR otp_secret IS NOT NULL", name: "users_dos_pasos_con_secreto"
  end

  create_table "valuations", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.date "date", null: false
    t.bigint "value_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "date"], name: "index_valuations_on_asset_id_and_date", unique: true
    t.check_constraint "value_cents >= 0", name: "valuations_valor_no_negativo"
  end

  create_table "wishlist_items", force: :cascade do |t|
    t.bigint "household_id", null: false
    t.string "name", null: false
    t.bigint "cost_cents"
    t.string "currency", limit: 3, null: false
    t.string "priority", default: "want", null: false
    t.bigint "category_id"
    t.string "store"
    t.string "url"
    t.string "status", default: "wished", null: false
    t.bigint "goal_id"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_id"], name: "index_wishlist_items_on_category_id"
    t.index ["goal_id"], name: "index_wishlist_items_on_goal_id"
    t.index ["household_id", "status"], name: "index_wishlist_items_on_household_id_and_status"
    t.check_constraint "cost_cents IS NULL OR cost_cents > 0", name: "wishlist_items_coste_positivo"
    t.check_constraint "priority::text = ANY (ARRAY['need'::character varying, 'want'::character varying, 'nice'::character varying]::text[])", name: "wishlist_items_priority_check"
    t.check_constraint "status::text = ANY (ARRAY['wished'::character varying, 'purchased'::character varying, 'discarded'::character varying]::text[])", name: "wishlist_items_status_check"
    t.check_constraint "url IS NULL OR url::text ~* '^https?://'::text", name: "wishlist_items_url_http"
  end

  add_foreign_key "accounts", "households"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "alert_deliveries", "users", on_delete: :cascade
  add_foreign_key "assets", "accounts", column: ["loan_account_id", "currency"], primary_key: ["id", "currency"], name: "assets_loan_currency_fk", on_delete: :restrict
  add_foreign_key "assets", "accounts", column: ["loan_account_id", "household_id"], primary_key: ["id", "household_id"], name: "assets_loan_household_fk", on_delete: :restrict
  add_foreign_key "assets", "households"
  add_foreign_key "budget_lines", "accounts"
  add_foreign_key "budget_lines", "budgets", on_delete: :cascade
  add_foreign_key "budget_lines", "categories"
  add_foreign_key "budgets", "households"
  add_foreign_key "categories", "categories", column: ["parent_id", "kind"], primary_key: ["id", "kind"], name: "categories_parent_kind_fk", on_delete: :restrict
  add_foreign_key "categories", "households"
  add_foreign_key "categorization_rules", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "categorization_rules_account_household_fk", on_delete: :cascade
  add_foreign_key "categorization_rules", "accounts", column: ["counter_account_id", "household_id"], primary_key: ["id", "household_id"], name: "categorization_rules_counter_account_household_fk", on_delete: :cascade
  add_foreign_key "categorization_rules", "categories", column: ["category_id", "household_id"], primary_key: ["id", "household_id"], name: "categorization_rules_category_household_fk", on_delete: :cascade
  add_foreign_key "categorization_rules", "households"
  add_foreign_key "contributions", "goals"
  add_foreign_key "contributions", "transactions", on_delete: :cascade
  add_foreign_key "goal_tasks", "goals", on_delete: :cascade
  add_foreign_key "goals", "accounts", column: ["account_id", "currency"], primary_key: ["id", "currency"], name: "goals_account_currency_fk", on_delete: :restrict
  add_foreign_key "goals", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "goals_account_household_fk", on_delete: :restrict
  add_foreign_key "goals", "households"
  add_foreign_key "holdings", "accounts", column: ["account_id", "currency"], primary_key: ["id", "currency"], name: "holdings_account_currency_fk", on_delete: :restrict
  add_foreign_key "holdings", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "holdings_account_household_fk", on_delete: :restrict
  add_foreign_key "holdings", "households"
  add_foreign_key "holdings", "securities", column: ["security_id", "currency"], primary_key: ["id", "currency"], name: "holdings_security_currency_fk", on_delete: :restrict
  add_foreign_key "holdings", "securities", column: ["security_id", "household_id"], primary_key: ["id", "household_id"], name: "holdings_security_household_fk", on_delete: :restrict
  add_foreign_key "import_rows", "accounts", column: "counter_account_id", on_delete: :nullify
  add_foreign_key "import_rows", "categories", on_delete: :nullify
  add_foreign_key "import_rows", "categorization_rules", on_delete: :nullify
  add_foreign_key "import_rows", "imports", on_delete: :cascade
  add_foreign_key "import_rows", "transactions", column: "matched_transaction_id", on_delete: :nullify
  add_foreign_key "imports", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "imports_account_household_fk", on_delete: :restrict
  add_foreign_key "imports", "households"
  add_foreign_key "memberships", "households"
  add_foreign_key "memberships", "users"
  add_foreign_key "milestones", "goals", on_delete: :cascade
  add_foreign_key "net_worth_lines", "net_worth_snapshots", on_delete: :cascade
  add_foreign_key "net_worth_snapshots", "households"
  add_foreign_key "notification_preferences", "memberships", column: ["user_id", "household_id"], primary_key: ["user_id", "household_id"], name: "notification_preferences_membership_fk", on_delete: :cascade
  add_foreign_key "prices", "securities", on_delete: :restrict
  add_foreign_key "recurring_candidate_dismissals", "households"
  add_foreign_key "recurring_payment_skips", "recurring_payments", on_delete: :cascade
  add_foreign_key "recurring_payments", "accounts", column: ["account_id", "currency"], primary_key: ["id", "currency"], name: "recurring_payments_account_currency_fk", on_delete: :restrict
  add_foreign_key "recurring_payments", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "recurring_payments_account_household_fk", on_delete: :restrict
  add_foreign_key "recurring_payments", "accounts", column: ["to_account_id", "currency"], primary_key: ["id", "currency"], name: "recurring_payments_to_account_currency_fk", on_delete: :restrict
  add_foreign_key "recurring_payments", "accounts", column: ["to_account_id", "household_id"], primary_key: ["id", "household_id"], name: "recurring_payments_to_account_household_fk", on_delete: :restrict
  add_foreign_key "recurring_payments", "categories", column: ["category_id", "household_id"], primary_key: ["id", "household_id"], name: "recurring_payments_category_household_fk", on_delete: :restrict
  add_foreign_key "recurring_payments", "households"
  add_foreign_key "securities", "households"
  add_foreign_key "sessions", "users"
  add_foreign_key "trades", "holdings", on_delete: :restrict
  add_foreign_key "trades", "transactions", on_delete: :restrict
  add_foreign_key "transactions", "accounts", column: ["account_id", "currency"], primary_key: ["id", "currency"], name: "transactions_account_currency_fk", on_delete: :restrict
  add_foreign_key "transactions", "accounts", column: ["account_id", "household_id"], primary_key: ["id", "household_id"], name: "transactions_account_household_fk", on_delete: :restrict
  add_foreign_key "transactions", "categories", column: ["category_id", "household_id"], primary_key: ["id", "household_id"], name: "transactions_category_household_fk", on_delete: :restrict
  add_foreign_key "transactions", "households"
  add_foreign_key "transactions", "recurring_payments", on_delete: :restrict
  add_foreign_key "transactions", "transfers", on_delete: :restrict
  add_foreign_key "transfers", "households"
  add_foreign_key "valuations", "assets", on_delete: :restrict
  add_foreign_key "wishlist_items", "categories", column: ["category_id", "household_id"], primary_key: ["id", "household_id"], name: "wishlist_items_category_household_fk", on_delete: :restrict
  add_foreign_key "wishlist_items", "goals", on_delete: :nullify
  add_foreign_key "wishlist_items", "households"
end
