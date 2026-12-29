require "rails_helper"

# Presupuesto de US-0112: menos de 15 consultas por página, con datos del seed
# de rendimiento. El número no depende del volumen si no hay N+1; el p95 con
# 10 000 movimientos lo mide bin/perf.
RSpec.describe "Número de consultas (US-0112)", type: :request do
  MAX_QUERIES = 15

  let(:today) { Date.new(2026, 11, 24) }
  let(:household) { Household.find_by!(name: "Rendimiento") }
  let(:account) { Account.find_by!(household_id: household.id, name: "Corriente BBVA") }
  let(:food) { Category.find_by!(household_id: household.id, name: "Alimentación", parent_id: nil) }

  around { |example| travel_to(today) { example.run } }

  before do
    PerformanceSeed.new(total: 1_500, today: today, password: "password1234").call
    # Vencimientos (US-0202): de los tres tipos, con y sin movimiento generado
    savings = Account.create!(household: household, name: "Ahorro vencimientos", kind: "savings", currency: "EUR",
                              opening_balance_cents: 0, opening_date: today)
    salary = Category.find_by!(household_id: household.id, kind: "income", parent_id: nil)
    [ { flow: "expense", category_id: food.id }, { flow: "income", category_id: salary.id },
      { flow: "transfer", to_account_id: savings.id } ].each_with_index do |attributes, index|
      2.times do |copy|
        household.recurring_payments.create!(name: "Recurrente #{index}-#{copy}", account_id: account.id, amount_input: "10",
                                             frequency: "weekly", starts_on: today + index + copy, **attributes)
          .generate_scheduled!
      end
    end
    sign_in_as(User.find_by!(email_address: "perf@tholos.local"))
  end

  # Presupuesto de noviembre con una partida por cada categoría elegible
  def with_budget
    budget = household.budgets.create!(month: Date.new(2026, 11, 1))
    BudgetLine.eligible_categories(household).each { |category| budget.lines.create!(category: category, amount_cents: 10_000) }
    true
  end

  def queries_for(path)
    queries = []
    callback = lambda do |*, payload|
      queries << payload[:sql] unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached]
    end
    ActiveRecord::Base.connection_pool.clear_query_cache # la del login no cuenta (QueryCounter)
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get path }
    expect(response).to have_http_status(:ok)
    queries
  end

  {
    "Movimientos" => ->(_) { transactions_path },
    "Movimientos con una cuenta (saldo acumulado)" => ->(spec) { transactions_path(account_id: spec.account.id) },
    "Movimientos con cuenta, categoría, estado y texto" =>
      ->(spec) { transactions_path(account_id: spec.account.id, category_id: spec.food.id, status: "cleared", q: "mercadona") },
    "Movimientos de un mes con transferencias, página 2" => ->(_) { transactions_path(month: "2026-10", page: 2) },
    "Cuentas" => ->(_) { accounts_path },
    "Detalle de una cuenta" => ->(spec) { account_path(spec.account) },
    "Dashboard con los vencimientos de 30 días (US-0202)" => ->(_) { dashboard_path(dias: 30) },
    "Calendario de vencimientos (US-0202)" => ->(_) { recurring_payments_calendar_path },
    "Presupuesto del mes con todas las partidas (IT-09)" => ->(spec) { spec.with_budget && budget_path("2026-11") },
    "Dashboard con presupuesto y partidas en riesgo (US-0307)" => ->(spec) { spec.with_budget && dashboard_path(dias: 30) },
    # El seed trae metas y huchas con aportaciones (US-0410): también salen en los dashboards
    "Metas (US-0401)" => ->(_) { goals_path },
    "Huchas (US-0407)" => ->(_) { goals_path(tipo: "huchas") },
    "Deseos (US-0408)" => ->(_) { wishlist_items_path(estado: "todos") },
    "Detalle de una hucha con aportaciones (US-0406)" => ->(spec) { goal_path(Goal.find_by!(household_id: spec.household.id, name: "Vacaciones")) },
    "Detalle de una meta que sigue un préstamo (US-0403)" =>
      ->(spec) { goal_path(Goal.find_by!(household_id: spec.household.id, name: "Amortizar préstamo coche")) },
    # El seed trae 12 posiciones con dos años de operaciones y precios (US-0503)
    "Inversiones (US-0503)" => ->(_) { holdings_path },
    "Detalle de una posición (US-0503)" => ->(spec) { holding_path(Holding.where(household_id: spec.household.id).first) },
    "Ficha de un valor con precios (US-0504)" => ->(spec) { security_path(Security.where(household_id: spec.household.id).first) },
    # El seed trae 10 bienes con un préstamo y dos años de valoraciones (US-0507)
    "Patrimonio con cinco años de snapshots (US-0507, US-0509)" => ->(_) { net_worth_path(rango: "todo") },
    "Histórico del patrimonio (US-0508)" => ->(_) { net_worth_snapshots_path },
    "Detalle de un snapshot (US-0508)" => ->(spec) { net_worth_snapshot_path(NetWorthSnapshot.where(household_id: spec.household.id).first) },
    "Bienes (US-0505)" => ->(_) { net_worth_assets_path },
    "Ficha de un bien con préstamo (US-0506)" =>
      ->(spec) { net_worth_asset_path(Asset.where(household_id: spec.household.id).where.not(loan_account_id: nil).first) },
    "Informe mensual (US-0305)" => ->(_) { monthly_report_path("2026-11") },
    "Informe anual (US-0306)" => ->(_) { yearly_report_path(2026) }
  }.each do |page, path|
    it "#{page}: menos de #{MAX_QUERIES} consultas" do
      queries = queries_for(instance_exec(self, &path))

      expect(queries.size).to be < MAX_QUERIES, "#{queries.size} consultas:\n#{queries.join("\n")}"
    end
  end
end
