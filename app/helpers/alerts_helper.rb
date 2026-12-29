module AlertsHelper
  def alert_money(cents, currency)
    MoneyComponent.new(cents: cents, currency: currency).formatted_amount
  end

  # "Netflix vence el 1 de enero", "Ocio ha superado su presupuesto", "Viaje va con retraso"
  def alert_title(alert)
    case alert.kind
    when "upcoming_payment"
      key = { 0 => "today", 1 => "tomorrow" }.fetch(alert.detail.days_until, "later")
      t("alerts.upcoming_payment.title.#{key}", name: alert.detail.name, date: l(alert.detail.date, format: :day_month))
    when "budget_exceeded" then t("alerts.budget_exceeded.title", name: alert.detail.category.name)
    when "goal_behind" then t("alerts.goal_behind.title", name: alert.detail.name)
    end
  end

  def alert_text(alert)
    detail = alert.detail
    case alert.kind
    when "upcoming_payment"
      alert_money(detail.amount_cents.abs, alert.currency)
    when "budget_exceeded"
      t("alerts.budget_exceeded.text", spent: alert_money(detail.actual_cents, alert.currency),
        budgeted: alert_money(detail.budgeted_cents, alert.currency), month: l(alert.period, format: :month_year))
    when "goal_behind"
      t("alerts.goal_behind.text", current: alert_money(detail.current_cents, alert.currency),
        target: alert_money(detail.target_cents, alert.currency), date: l(detail.target_on, format: :short))
    end
  end

  # Su pantalla, con sesión
  def alert_url(alert)
    case alert.kind
    when "upcoming_payment" then edit_recurring_payment_url(alert.subject)
    when "budget_exceeded" then budget_url(alert.period.strftime("%Y-%m"))
    when "goal_behind" then goal_url(alert.subject)
    end
  end
end
