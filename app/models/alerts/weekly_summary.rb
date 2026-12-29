module Alerts
  # El resumen de la semana anterior, de lunes a domingo (US-0614). Las cifras son
  # las del informe para esos días (en moneda base), las del presupuesto del mes
  # del domingo y las de los próximos vencimientos.
  class WeeklySummary
    TOP_EXPENSES = 5
    UPCOMING_DAYS = 7

    attr_reader :household, :week

    def initialize(household, today: Date.current)
      @household = household
      @today = today
      @week = today.prev_week(:monday)..today.prev_week(:sunday)
    end

    def report
      @report ||= Reports::Period.new(household, week)
    end

    def top_expenses
      report.expense_rows.first(TOP_EXPENSES)
    end

    # nil si ese mes no tiene presupuesto
    def budget
      return @budget if defined?(@budget)

      record = Budget.find_by(household_id: household.id, month: month)
      @budget = record && BudgetOverview.new(record)
    end

    def month
      week.last.beginning_of_month
    end

    def over_budget_names
      budget.rows.flat_map { |row| row.parent? ? row.children : [ row ] }.select { |row| row.state == "over" }.map { |row| row.category.name }
    end

    # Hoy y los seis días siguientes; con los ingresos, porque es una previsión
    def upcoming
      @upcoming ||= RecurringPayments::Upcoming.new(household, from: @today, to: @today + UPCOMING_DAYS - 1, today: @today).items
    end

    # Para anotarlo en AlertDelivery: uno por hogar y semana
    def alert
      Alert.new("weekly_summary", household, week.first, household.base_currency, self)
    end
  end
end
