# Tarjetas del dashboard (US-0307), salvo los vencimientos, que ya traía
# RecurringPayments::Upcoming (US-0202). Reutiliza lo que ya existe: saldos de
# Account.balances_for, el mes en curso de Reports::Monthly y el estado de las
# partidas de BudgetOverview (US-0303).
class DashboardOverview
  AT_RISK_LIMIT = 5
  RECENT_LIMIT = 6
  TOP_GOALS_LIMIT = 4

  attr_reader :household, :today

  def initialize(household, today: Date.current)
    @household = household
    @today = today
  end

  # Saldo actual de las cuentas abiertas de activo, cada moneda en la suya:
  # { "EUR" => 1234500, "USD" => 20000 }
  def available_by_currency
    @available_by_currency ||= totals_by_currency(open_accounts.reject(&:liability?))
  end

  # El total en moneda base con el tipo de hoy (US-0612). Lo que no tiene tipo
  # queda fuera; nil si no hay ninguna cuenta que sumar.
  def available_cents
    convertible = available_by_currency.select { |currency, _| converter.convertible?(currency) }
    convertible.sum { |currency, cents| converter.convert(cents, from: currency) } if convertible.any?
  end

  # Lo que queda fuera del total por no tener tipo de cambio
  def available_without_rate
    available_by_currency.reject { |currency, _| converter.convertible?(currency) }
  end

  # Tarjetas y préstamos, aparte (saldo negativo = deuda)
  def liabilities_by_currency
    totals_by_currency(open_accounts.select(&:liability?))
  end

  # Ingresos, gastos y balance del mes en curso
  def month
    @month ||= Reports::Monthly.new(household, today, categories: categories)
  end

  def budget
    return @budget if defined?(@budget)

    # Con sus partidas, en una sola consulta (find_by haría dos)
    @budget = Budget.eager_load(:lines).where(household_id: household.id, month: today.beginning_of_month).to_a.first
  end

  # Las partidas cerca del límite o excedidas, de más a menos consumo (una de
  # 0 € con gasto no tiene %, va primero)
  def lines_at_risk
    return [] unless budget

    # El gasto por categoría ya lo tiene el informe del mes (misma definición)
    overview = BudgetOverview.new(budget, categories: categories.select(&:expense?), spent_by_category: month.expense_by_category)
    @lines_at_risk ||= overview.rows.flat_map { |row| row.parent? ? row.children : [ row ] }
      .select { |row| row.state.in?(%w[ warning over ]) }
      .sort_by { |row| row.percent ? -row.percent : -Float::INFINITY }
      .first(AT_RISK_LIMIT)
  end

  # --- Metas y huchas (US-0410) ---

  # Las no archivadas con su avance: una consulta (las aportaciones van en la
  # misma) y los saldos de las cuentas que ya tiene el dashboard. Aquí no se
  # guarda nada: el estado ya enseña "completada" al llegar al 100 %.
  def goals
    @goals ||= Goal.load_progress(Goal.where(household_id: household.id).visible.ordered.with_contributed.to_a,
                                  accounts: accounts, balances: balances)
  end

  # { "on_track" => 2, "behind" => 1, "completed" => 1, "paused" => 0 }
  def goal_counts
    @goal_counts ||= goals.map { |goal| goal.state(today) }.tally
  end

  # Las que siguen en marcha (en curso o retrasadas), por prioridad
  def top_goals
    goals.select { |goal| goal.state(today).in?(%w[ on_track behind ]) }.first(TOP_GOALS_LIMIT)
  end

  def sinking_funds?
    goals.any? { |goal| goal.sinking_fund? && goal.currency == household.base_currency }
  end

  # Dinero asignado a huchas en moneda base: Σ avance de las no archivadas
  # (una completada aún guarda su dinero hasta que se gasta)
  def assigned_to_sinking_funds_cents
    goals.select { |goal| goal.sinking_fund? && goal.currency == household.base_currency }.sum(&:current_cents)
  end

  # Saldo disponible en moneda base menos lo asignado a huchas (PRD-F4 §9)
  def available_without_sinking_funds_cents
    available_cents.to_i - assigned_to_sinking_funds_cents
  end

  # Últimos movimientos reales (sin los programados)
  def recent_transactions
    @recent_transactions ||= Transaction.actual.where(household_id: household.id).recent_first.limit(RECENT_LIMIT).to_a
  end

  def account_for(transaction)
    accounts_by_id.fetch(transaction.account_id)
  end

  def category_for(transaction)
    categories_by_id[transaction.category_id] if transaction.category_id
  end

  # Todas las del hogar (también cerradas y archivadas), cargadas una vez: las
  # reutilizan el informe del mes, el presupuesto y los vencimientos
  def accounts
    @accounts ||= Account.where(household_id: household.id).ordered.to_a
  end

  def categories
    @categories ||= Category.where(household_id: household.id).ordered.to_a
  end

  private

    def accounts_by_id
      @accounts_by_id ||= accounts.index_by(&:id)
    end

    def open_accounts
      accounts.select(&:open?)
    end

    def balances
      @balances ||= Account.balances_for(open_accounts)
    end

    # Sin consulta si todas las cuentas están en la moneda base
    def converter
      @converter ||= ExchangeRate.converter(available_by_currency.keys, on: today, to: household.base_currency)
    end

    def totals_by_currency(list)
      Account.totals_by_currency(list, balances).transform_values(&:first)
    end

    def categories_by_id
      @categories_by_id ||= categories.index_by(&:id)
    end
end
