module Alerts
  # Los avisos de una preferencia activada (US-0608). Cada uno sale de lo mismo
  # que enseña su pantalla (vencimientos, presupuesto, metas): el correo nunca la
  # contradice.
  class Detector
    def initialize(preference, today: Date.current)
      @preference = preference
      @household = preference.household
      @today = today
    end

    def alerts
      case @preference.kind
      when "upcoming_payment" then upcoming_payments
      when "budget_exceeded" then exceeded_budget_lines
      when "goal_behind" then behind_goals
      else []
      end
    end

    private
      # Pagos y transferencias que vencen de hoy a dentro de N días, sin
      # registrar. Un ingreso no es un vencimiento.
      def upcoming_payments
        RecurringPayments::Upcoming.new(@household, from: @today, to: @today + @preference.days_before, today: @today)
          .items.reject(&:income?)
          .map { |item| Alert.new("upcoming_payment", item.recurring_payment, item.date, item.currency, item) }
      end

      # El mes de ayer, no el de hoy: lo gastado el último día del mes se avisa
      # el día 1. Las partidas de ahorro y deuda no cuentan: pasarse no es un problema.
      def exceeded_budget_lines
        month = (@today - 1).beginning_of_month
        budget = Budget.find_by(household_id: @household.id, month: month)
        return [] unless budget

        BudgetOverview.new(budget).rows.flat_map { |row| row.parent? ? row.children : [ row ] }
          .select { |row| row.state == "over" }
          .map { |row| Alert.new("budget_exceeded", row.line, month, budget.currency, row) }
      end

      def behind_goals
        Goal.with_progress(@household.goals.active.ordered)
          .select { |goal| goal.state(@today) == "behind" }
          .map { |goal| Alert.new("goal_behind", goal, @today.beginning_of_month, goal.currency, goal) }
      end
  end
end
