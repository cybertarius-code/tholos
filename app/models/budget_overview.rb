# Lo que enseña /presupuesto/:mes: las partidas en el orden de las categorías,
# con cada padre que tiene hijas como fila de suma (ADR-0015, US-0301), y el
# gasto real de cada una (US-0303).
#
# Real = movimientos conciliados o pendientes del mes (Transaction.actual), sin
# transferencias ni ajustes, en la moneda del presupuesto y con signo: una
# devolución resta del gasto (ADR-0014 H). Lo de otras monedas se convierte con
# el tipo de su día, igual que en los informes (US-0612); sin tipo, queda fuera
# con un aviso.
class BudgetOverview
  # line: la partida (nil en la fila de un padre con hijas); children: sus hijas
  Row = Data.define(:category, :line, :children, :spent_cents) do
    def parent?
      line.nil?
    end

    def budgeted_cents
      parent? ? children.sum(&:budgeted_cents) : line.amount_cents
    end

    # Lo apuntado directamente en el padre no entra aquí (va a no presupuestados)
    def actual_cents
      parent? ? children.sum(&:actual_cents) : spent_cents
    end

    def remaining_cents
      budgeted_cents - actual_cents
    end

    def percent
      BudgetLine.percent_for(budgeted_cents, actual_cents)
    end

    def state
      BudgetLine.state_for(budgeted_cents, actual_cents)
    end
  end

  # Partida por cuenta destino (US-0310): ahorro, inversión o deuda
  AccountRow = Data.define(:account, :line, :actual_cents) do
    def budgeted_cents = line.amount_cents
    def remaining_cents = budgeted_cents - actual_cents
    def percent = BudgetLine.percent_for(budgeted_cents, actual_cents)
    def state = BudgetLine.state_for(budgeted_cents, actual_cents)
  end

  attr_reader :budget

  # categories (las de gasto del hogar) y spent_by_category ({ id => céntimos }
  # del mes, como Reports::Monthly#expense_by_category): si ya están calculados
  def initialize(budget, categories: nil, spent_by_category: nil)
    @budget = budget
    @categories = categories
    @spent_by_category = spent_by_category
  end

  # Partidas por categoría (el gasto)
  def lines
    @lines ||= all_lines.select(&:category_id)
  end

  # Partidas por cuenta destino, en el orden de las cuentas. El real es lo que
  # entra en la cuenta por transferencias en el mes, con signo: sacar del
  # ahorro resta (US-0310). Fuera del total de gasto presupuestado.
  def account_rows
    @account_rows ||= build_account_rows
  end

  # Para añadir una partida de ahorro o deuda: las cuentas elegibles sin partida
  def available_accounts
    taken = all_lines.filter_map(&:account_id)
    Account.where(household_id: budget.household_id).open.where(kind: BudgetLine::ACCOUNT_KINDS, currency: budget.currency)
      .where.not(id: taken).ordered.to_a
  end

  # Padres en su orden; dentro, las hijas con partida en el suyo
  def rows
    @rows ||= begin
      by_category = lines.index_by(&:category_id)
      roots.filter_map do |root|
        children = children_of(root).filter_map { |child| by_category[child.id] && line_row(child, by_category[child.id]) }
        if children.any?
          Row.new(root, nil, children, nil)
        elsif by_category[root.id]
          line_row(root, by_category[root.id])
        end
      end
    end
  end

  def budgeted_cents
    lines.sum(&:amount_cents)
  end

  # Gastado en las categorías con partida
  def spent_in_lines_cents
    rows.sum(&:actual_cents)
  end

  def remaining_cents
    budgeted_cents - spent_in_lines_cents
  end

  # Un grupo de no presupuestados (US-0308): la categoría (nil = sin
  # categoría), si es un padre con hijas ("{Padre} (general)") y sus movimientos
  UnbudgetedGroup = Data.define(:category, :general, :movements) do
    # base_cents: el importe en la moneda del presupuesto
    def spent_cents = -movements.sum(&:base_cents)
  end

  # Gastos reales del mes sin partida: su categoría no tiene partida, es un
  # padre con hijas (nunca la tiene) o no tienen categoría. Partidas + no
  # presupuestado = gasto del mes (US-0305).
  def unbudgeted_groups
    @unbudgeted_groups ||= begin
      budgeted = lines.map(&:category_id)
      base_cents = Arel.sql(ExchangeRate.base_cents_sql(budget.currency))
      movements = spending.where(base_cents.not_eq(nil)).select("transactions.*", base_cents.as("base_cents"))
      movements = movements.where.not(category_id: budgeted).or(movements.where(category_id: nil)) if budgeted.any?
      parents = categories.reject(&:root?).map(&:parent_id).to_set
      # Las categorías ya están cargadas (todas las de gasto): sin includes
      by_id = categories.index_by(&:id)
      movements.order(date: :desc, id: :desc).to_a
        .group_by(&:category_id)
        .map { |category_id, group| UnbudgetedGroup.new(by_id[category_id], parents.include?(category_id), group) }
        .sort_by { |group| [ -group.spent_cents, group.category ? 0 : 1, group.category&.name.to_s ] }
    end
  end

  def unbudgeted_cents
    unbudgeted_groups.sum(&:spent_cents)
  end

  # Gasto total del mes en la moneda del presupuesto
  def spent_cents
    spent_in_lines_cents + unbudgeted_cents
  end

  # Ingresos reales del mes en la moneda del presupuesto (US-0304): categorías
  # de ingreso, o sin categoría y en positivo, con signo (un ingreso negativo resta)
  def income_cents
    income_totals.values.sum { |totals| totals.base.to_i }
  end

  # % del objetivo de ingresos, o nil sin objetivo (o con objetivo de 0 €)
  def income_percent
    goal = budget.income_goal_cents
    return if goal.nil? || goal.zero?

    Rational(income_cents * 100, goal)
  end

  # Ingresos y gastos del mes en otras monedas, cada una en la suya: lo que está
  # incluido y convertido, y lo que queda fuera por no tener tipo { "USD" => 12000 }
  def converted_income = in_other_currencies(income_totals, &:original)
  def other_currency_income = in_other_currencies(income_totals, &:missing)
  def converted_spend = in_other_currencies(spend_totals, &:original)
  def other_currency_spend = in_other_currencies(spend_totals, &:missing)

  # Para "Añadir partida": hojas de gasto activas sin partida este mes, por padre
  def available_categories
    taken = lines.map(&:category_id).to_set
    roots.reject(&:archived?).filter_map do |root|
      children = children_of(root).reject(&:archived?)
      options = (children.any? ? children : [ root ]).reject { |category| taken.include?(category.id) }
      [ root, options ] if options.any?
    end
  end

  private
    def build_account_rows
      account_lines = all_lines.select(&:account_id)
      return [] if account_lines.empty?

      accounts = Account.where(id: account_lines.map(&:account_id)).ordered.to_a
      received = Transaction.actual.where(account_id: accounts.map(&:id), date: budget.month_range)
        .where.not(transfer_id: nil).group(:account_id).sum(:amount_cents)
      by_account = account_lines.index_by(&:account_id)
      accounts.map { |account| AccountRow.new(account, by_account[account.id], received.fetch(account.id, 0)) }
    end

    def all_lines
      @all_lines ||= budget.lines.loaded? ? budget.lines.to_a : BudgetLine.where(budget_id: budget.id).to_a
    end

    def line_row(category, line)
      Row.new(category, line, [], spent_by_category.fetch(category.id, 0))
    end

    # Sumas de una moneda (ExchangeRate.totals_sql), con el signo del flujo
    Totals = Data.define(:base, :original, :missing)

    # { "EUR" => Totals, "USD" => Totals }, en una consulta
    def income_totals
      @income_totals ||= incoming.group("transactions.currency").pluck("transactions.currency", *ExchangeRate.totals_sql(budget.currency))
        .to_h { |currency, *sums| [ currency, Totals.new(*sums) ] }
    end

    # Gasto neto por categoría y moneda, en una consulta: { [ id, "USD" ] => Totals }
    def spend_by_category_and_currency
      @spend_by_category_and_currency ||= spending.group("transactions.category_id", "transactions.currency")
        .pluck("transactions.category_id", "transactions.currency", *ExchangeRate.totals_sql(budget.currency))
        .to_h { |category_id, currency, *sums| [ [ category_id, currency ], Totals.new(*sums.map { |cents| cents && -cents }) ] }
    end

    def spend_totals
      @spend_totals ||= spend_by_category_and_currency.group_by { |(_, currency), _| currency }.transform_values do |rows|
        Totals.new(*%i[ base original missing ].map { |name| rows.sum { |_, totals| totals.public_send(name).to_i } })
      end
    end

    def in_other_currencies(totals_by_currency, &amount)
      totals_by_currency.except(budget.currency).transform_values(&amount).reject { |_, cents| cents.zero? }.sort.to_h
    end

    # Gasto neto por categoría en la moneda del presupuesto
    def spent_by_category
      @spent_by_category ||= spend_by_category_and_currency.each_with_object(Hash.new(0)) do |((category_id, _), totals), sums|
        sums[category_id] += totals.base.to_i
      end
    end

    # Movimientos de gasto reales del mes: categoría de gasto, o sin categoría y
    # en negativo (ADR-0014 H)
    def spending
      Transaction.actual.income_and_expense.with_exchange_rate
        .where(household_id: budget.household_id, date: budget.month_range)
        .left_joins(:category)
        .where("categories.kind = 'expense' OR (transactions.category_id IS NULL AND transactions.amount_cents < 0)")
    end

    def incoming
      Transaction.actual.income_and_expense.with_exchange_rate
        .where(household_id: budget.household_id, date: budget.month_range)
        .left_joins(:category)
        .where("categories.kind = 'income' OR (transactions.category_id IS NULL AND transactions.amount_cents > 0)")
    end

    # Todas las de gasto del hogar (también las archivadas: pueden tener partida de antes)
    def categories
      @categories ||= Category.where(household_id: budget.household_id).expense.ordered.to_a
    end

    def roots
      categories.select(&:root?)
    end

    def children_of(root)
      (@children ||= categories.reject(&:root?).group_by(&:parent_id)).fetch(root.id, [])
    end
end
