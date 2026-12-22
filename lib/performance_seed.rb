# Seed de rendimiento (US-0112): un hogar "Rendimiento" con 8 cuentas, las
# categorías por defecto y 10 000 movimientos repartidos en 3 años, para medir
# las listas con bin/perf antes de tener ese volumen real.
#
# - Determinista: Random.new(42) y fechas relativas a `today`.
# - Rápido: insert_all por lotes, sin validaciones ni callbacks. Respeta los
#   CHECK y las FK de la BD (importe distinto de cero, un solo tipo, moneda de
#   la cuenta, hogar), que la BD comprueba igualmente.
# - Idempotente: si el hogar ya tiene movimientos, no hace nada.
# - Todo o nada: una única transacción.
# - Nunca en producción.
#
# Uso: bin/rails perf:seed (o PerformanceSeed.new(total: 500).call en specs).
class PerformanceSeed
  class ProductionError < StandardError; end

  EMAIL = "perf@tholos.local".freeze
  HOUSEHOLD_NAME = "Rendimiento".freeze
  YEARS = 3
  BATCH_SIZE = 1_000

  ACCOUNTS = [
    { name: "Corriente BBVA", kind: "checking", opening: 250_000 },
    { name: "Corriente Sabadell", kind: "checking", opening: 120_000 },
    { name: "Ahorro", kind: "savings", opening: 1_500_000 },
    { name: "Efectivo", kind: "cash", opening: 15_000 },
    { name: "Visa", kind: "credit_card", opening: -45_000 },
    { name: "Mastercard", kind: "credit_card", opening: -12_000 },
    { name: "Préstamo coche", kind: "loan", opening: -1_200_000 },
    { name: "Fondo indexado", kind: "investment", opening: 800_000 }
  ].freeze

  # Dónde caen los gastos y con qué peso
  EXPENSE_ACCOUNTS = { "Corriente BBVA" => 5, "Visa" => 3, "Efectivo" => 2, "Mastercard" => 1, "Corriente Sabadell" => 1 }.freeze

  PAYEES = [
    "Mercadona", "Lidl", "Carrefour", "Día", "Repsol", "Cepsa", "Renfe", "Metro de Madrid", "Amazon",
    "El Corte Inglés", "Zara", "Decathlon", "Farmacia", "Iberdrola", "Endesa", "Movistar", "Netflix",
    "Spotify", "Bar Manolo", "Restaurante La Tasca", "Telepizza", "Ikea", "Leroy Merlin", "Cabify", nil
  ].freeze

  NOTES = [ nil, nil, nil, nil, "Compra semanal", "Regalo", "Con tarjeta", "Pagado a medias", "Revisar" ].freeze

  attr_reader :total, :today, :household

  def initialize(total: 10_000, today: Date.current, password: ENV.fetch("THOLOS_PERF_PASSWORD", "tholos-perf-local"))
    @total = total
    @today = today
    @password = password
    @random = Random.new(42)
  end

  # Devuelve el número de movimientos creados (0 si ya existían)
  def call
    raise ProductionError, "El seed de rendimiento no se ejecuta en producción" if Rails.env.production?

    ActiveRecord::Base.transaction do
      @household = find_or_create_household
      @household.seed_default_categories!
      next 0 if Transaction.exists?(household_id: @household.id)

      create_accounts
      insert_movements
    end.tap do
      create_goals
      create_investments
      create_assets
      create_dollars
      create_snapshots
    end
  end

  # Inversiones (US-0503): 12 valores en la cuenta "Fondo indexado", con
  # compras mensuales de dos años, alguna venta y un precio por mes. Una
  # posición queda cerrada. Solo si el hogar aún no tiene valores.
  SECURITIES = 12

  # Bienes (US-0505): el primero, con el préstamo del coche; todos con una
  # valoración al mes durante dos años. Solo si el hogar aún no tiene bienes.
  ASSETS = 10

  # Metas y huchas (US-0410): con cuenta, con aportaciones y huchas con dos
  # años de aportaciones mensuales. Solo si el hogar aún no tiene metas.
  GOALS = [
    { name: "Fondo de emergencia", kind: "savings", target: 2_000_000, account: "Ahorro", priority: "high" },
    { name: "Amortizar préstamo coche", kind: "debt_payoff", target: 1_200_000, account: "Préstamo coche", priority: "medium" },
    { name: "Liquidar Visa", kind: "debt_payoff", target: 45_000, account: "Visa" },
    { name: "Entrada piso", kind: "savings", target: 3_000_000, starting: 500_000, years: 2 },
    { name: "Jubilación", kind: "other", target: 10_000_000, account: "Fondo indexado", priority: "low" },
    { name: "Viaje a Japón", kind: "savings", target: 400_000, starting: 50_000 },
    { name: "Seguro del coche", kind: "sinking_fund", target: 60_000, monthly: 5_000 },
    { name: "Regalos de Navidad", kind: "sinking_fund", target: 80_000, monthly: 7_000 },
    { name: "Mantenimiento casa", kind: "sinking_fund", target: 150_000, monthly: 10_000 },
    { name: "Vacaciones", kind: "sinking_fund", target: 250_000, monthly: 20_000 }
  ].freeze

  private
    def create_goals
      return if Goal.exists?(household_id: @household.id)

      accounts = Account.where(household_id: @household.id).index_by(&:name)
      GOALS.each do |attributes|
        account = accounts[attributes[:account]]
        goal = Goal.create!(household: @household, name: attributes[:name], kind: attributes[:kind],
                            target_cents: attributes[:target], starting_cents: attributes[:starting].to_i,
                            priority: attributes[:priority], progress_source: account ? "account" : "contributions",
                            account: account, starts_on: today.prev_year(attributes.fetch(:years, 1)),
                            target_on: today.next_year(attributes.fetch(:years, 1)))
        next unless attributes[:monthly]

        rows = (0..23).map do |month|
          { goal_id: goal.id, amount_cents: attributes[:monthly], date: today.prev_month(month).beginning_of_month,
            created_at: Time.current, updated_at: Time.current }
        end
        Contribution.insert_all!(rows)
      end
    end

    # En lote (insert_all), como los movimientos: sin pasar por Trade#save,
    # que valida y crea el movimiento de efectivo de una en una
    def create_investments
      return if Security.exists?(household_id: @household.id)

      account = Account.find_by!(household_id: @household.id, name: "Fondo indexado")
      now = Time.current
      SECURITIES.times do |index|
        security = Security.create!(household: @household, name: "Fondo #{index + 1}", symbol: "F#{index + 1}",
                                    kind: Security::KINDS[index % Security::KINDS.size], currency: "EUR")
        holding = Holding.create!(household_id: @household.id, account_id: account.id, security_id: security.id, currency: "EUR")
        prices, trades = investment_rows(security, index)
        Price.insert_all!(prices.map { |date, cents| { security_id: security.id, date: date, price_cents: cents, created_at: now, updated_at: now } })
        movements = trades.map do |kind, date, quantity, amount|
          movement(account, kind == "buy" ? -amount : amount, date: date, status: "cleared", trade: true,
                   payee: "#{kind == "buy" ? "Compra" : "Venta"} de #{security.symbol}").merge(created_at: now, updated_at: now)
        end
        ids = Transaction.insert_all!(movements, returning: :id).rows.flatten
        Trade.insert_all!(trades.zip(ids).map do |(kind, date, quantity, amount), id|
          { holding_id: holding.id, kind: kind, date: date, quantity: quantity, amount_cents: amount, fee_cents: 0,
            transaction_id: id, created_at: now, updated_at: now }
        end)
        holding.refresh_status!
      end
    end

    # Un precio y una compra de 2 unidades al mes durante dos años, con una
    # venta de 1 cada seis meses; el primer valor, vendido entero hoy (cerrado)
    def investment_rows(security, index)
      price = 5_000 + (index * 1_000)
      prices = []
      trades = []
      23.downto(0) do |month|
        date = today.prev_month(month).beginning_of_month
        price = (price * (1 + (@random.rand - 0.45) / 20)).round
        prices << [ date, price ]
        trades << [ "buy", date, 2, price * 2 ]
        trades << [ "sell", date + 1, 1, price ] if month % 6 == 3
      end
      if index.zero?
        left = trades.sum { |kind, _, quantity, _| kind == "buy" ? quantity : -quantity }
        trades << [ "sell", today, left, 100_000 ]
      end
      [ prices, trades ]
    end

    def create_assets
      return if Asset.exists?(household_id: @household.id)

      loan = Account.find_by!(household_id: @household.id, name: "Préstamo coche")
      ASSETS.times do |index|
        value = 1_500_000 + (index * 400_000)
        asset = Asset.create!(household: @household, name: "Bien #{index + 1}", category: Asset::CATEGORIES[index % Asset::CATEGORIES.size],
                              purchased_on: today.prev_year(2), purchase_price_cents: value, currency: "EUR",
                              loan_account_id: (loan.id if index.zero?))
        Valuation.insert_all!((0..23).map do |month|
          { asset_id: asset.id, date: today.prev_month(month).beginning_of_month, value_cents: value - (month * 5_000),
            created_at: Time.current, updated_at: Time.current }
        end)
      end
    end

    # Una cuenta en USD con un 5 % de movimientos más y los tipos de tres años
    # (US-0612). Los tipos son inventados y globales: solo se crean si no hay
    # unos reales de esas fechas (bin/rails exchange_rates:backfill).
    def create_dollars
      return if Account.exists?(household_id: @household.id, currency: "USD")

      account = Account.create!(household: @household, name: "Cuenta en USD", kind: "checking", currency: "USD",
                                opening_balance_cents: 500_000, opening_date: start_date, position: ACCOUNTS.size)
      rows = Array.new(total / 20) do |index|
        income = (index % 10).zero?
        category = (income ? income_categories : expense_categories).sample(random: @random)
        movement(account, income ? cents(50_000, 300_000) : -cents(300, 15_000), category_id: category.id, payee: income ? "ACME Inc." : "GitHub")
      end
      Transaction.insert_all!(rows)

      return if ExchangeRate.exists?(currency: "USD", date: ..start_date + 7)

      dates = (start_date - 7..today).reject(&:on_weekend?)
      ExchangeRate.insert_all(dates.map { |date| { currency: "USD", date: date, rate: BigDecimal(105 + @random.rand(10)) / 100 } })
    end

    # Cinco años de cierres mensuales con 30 partidas cada uno (US-0509)
    def create_snapshots
      return if NetWorthSnapshot.exists?(household_id: @household.id)

      items = [ *Account.where(household_id: @household.id), *Holding.where(household_id: @household.id), *Asset.where(household_id: @household.id) ]
      59.downto(0) do |month|
        amount = 1_000_000 - (month * 5_000)
        classes = items.each_index.map { |index| NetWorth::CLASSIFICATIONS[index % 4] }
        debts = classes.count("liabilities")
        snapshot = NetWorthSnapshot.create!(household: @household, date: today.prev_month(month).beginning_of_month - 1, currency: "EUR", source: "auto",
                                            assets_cents: amount * (items.size - debts), liabilities_cents: amount * debts)
        NetWorthLine.insert_all!(items.zip(classes).map do |item, classification|
          { net_worth_snapshot_id: snapshot.id, item_type: item.class.name, item_id: item.id, label: "#{item.class.name} #{item.id}",
            classification: classification, amount_cents: classification == "liabilities" ? -amount : amount }
        end)
      end
    end

    def find_or_create_household
      user = User.includes(:households).find_by(email_address: EMAIL)
      user ||= User.create_with_household!(email: EMAIL, password: @password, household_name: HOUSEHOLD_NAME).then do |created|
        User.includes(:households).find(created.id)
      end
      user.households.find { |household| household.name == HOUSEHOLD_NAME } || user.households.first
    end

    def start_date
      today.prev_year(YEARS) + 1
    end

    def create_accounts
      @accounts = ACCOUNTS.each_with_index.to_h do |attributes, position|
        account = Account.create!(household: @household, name: attributes[:name], kind: attributes[:kind], currency: "EUR",
                                  opening_balance_cents: attributes[:opening], opening_date: start_date, position: position)
        [ account.name, account ]
      end
    end

    # Reparto: ~5 % de lados de transferencia, ~0,5 % ajustes, ~2 % ingresos y
    # el resto gastos. Hasta completar exactamente `total` filas.
    def insert_movements
      transfer_count = (total * 0.025).floor # dos lados cada una: ~5 % de filas
      adjustment_count = [ (total * 0.005).floor, 1 ].max
      income_count = (total * 0.02).floor
      expense_count = total - 2 * transfer_count - adjustment_count - income_count

      rows = []
      rows.concat(Array.new(expense_count) { expense_row })
      rows.concat(Array.new(income_count) { income_row })
      rows.concat(Array.new(adjustment_count) { adjustment_row })
      rows.concat(transfer_rows(transfer_count))

      rows.sort_by! { |row| [ row[:date], row[:amount_cents] ] }
      rows.each_slice(BATCH_SIZE) { |batch| Transaction.insert_all!(batch) }
      rows.size
    end

    def expense_row
      category = expense_categories.sample(random: @random)
      account = @accounts.fetch(weighted(EXPENSE_ACCOUNTS))
      movement(account, -cents(300, 15_000), category_id: category.id, payee: PAYEES.sample(random: @random),
               notes: NOTES.sample(random: @random))
    end

    def income_row
      category = income_categories.sample(random: @random)
      movement(@accounts.fetch("Corriente BBVA"), cents(5_000, 300_000), category_id: category.id, payee: "Nómina Empresa SA")
    end

    def adjustment_row
      account = @accounts.values.sample(random: @random)
      amount = cents(100, 5_000) * (@random.rand < 0.5 ? -1 : 1)
      movement(account, amount, adjustment: true, notes: "Ajuste al cuadrar")
    end

    # Pagos de tarjeta, ahorro, cajero y cuota del préstamo
    def transfer_rows(count)
      routes = [
        [ "Corriente BBVA", "Visa" ], [ "Corriente BBVA", "Mastercard" ], [ "Corriente BBVA", "Ahorro" ],
        [ "Corriente BBVA", "Efectivo" ], [ "Corriente Sabadell", "Préstamo coche" ], [ "Ahorro", "Fondo indexado" ],
        [ "Corriente Sabadell", "Corriente BBVA" ]
      ]
      return [] if count.zero?

      transfer_ids = Transfer.insert_all!(Array.new(count) { { household_id: @household.id } }, returning: :id).rows.flatten
      transfer_ids.flat_map do |transfer_id|
        from, to = routes.sample(random: @random)
        amount = cents(2_000, 80_000)
        date = random_date
        status = status_for(date)
        [
          movement(@accounts.fetch(from), -amount, transfer_id: transfer_id, date: date, status: status),
          movement(@accounts.fetch(to), amount, transfer_id: transfer_id, date: date, status: status)
        ]
      end
    end

    def movement(account, amount_cents, date: random_date, status: nil, **attributes)
      { household_id: @household.id, account_id: account.id, currency: account.currency, amount_cents: amount_cents,
        date: date, status: status || status_for(date), category_id: nil, payee: nil, notes: nil,
        transfer_id: nil, adjustment: false }.merge(attributes)
    end

    # El último 1 % del rango cae en el futuro (programado); lo de los últimos días, a veces pendiente
    def random_date
      span = (today - start_date).to_i
      start_date + @random.rand(span + (span / 100))
    end

    def status_for(date)
      if date > today
        "scheduled"
      elsif date > today - 5 && @random.rand < 0.5
        "pending"
      else
        "cleared"
      end
    end

    def cents(min, max)
      @random.rand(min..max)
    end

    def weighted(weights)
      pick = @random.rand(weights.values.sum)
      weights.each { |key, weight| return key if (pick -= weight).negative? }
    end

    def expense_categories
      @expense_categories ||= categories.select(&:expense?)
    end

    def income_categories
      @income_categories ||= categories.select(&:income?)
    end

    def categories
      @categories ||= Category.where(household_id: @household.id).order(:id).to_a
    end
end
