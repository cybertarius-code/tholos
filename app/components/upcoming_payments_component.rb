# Tarjeta "Próximos vencimientos" del dashboard (US-0202). Independiente del
# resto del dashboard, que llegará en F3 y F5. El conmutador 7 / 30 días
# recarga solo la tarjeta (Turbo Frame); el resto de enlaces salen del marco.
class UpcomingPaymentsComponent < ViewComponent::Base
  FRAME_ID = "upcoming_payments".freeze

  def initialize(upcoming:, days:, day_options: DashboardController::UPCOMING_DAYS)
    @upcoming = upcoming
    @days = days
    @day_options = day_options
  end

  def items
    @upcoming.items
  end

  def totals
    @upcoming.totals
  end

  def trials_ending
    @upcoming.trials_ending
  end

  # "La prueba de Disney+ acaba en 3 días" (hoy, mañana)
  def trial_message(payment)
    days = (payment.trial_ends_on - @upcoming.today).to_i
    key = { 0 => "today", 1 => "tomorrow" }.fetch(days, "future")
    t("recurring_payments.upcoming.trial_ending.#{key}", name: payment.name, count: days)
  end

  # Las partes del total que no son cero, en orden: sale, entra, entre cuentas
  def total_parts(amounts)
    %i[ outgoing incoming transfers ].filter_map do |key|
      [ key, amounts[key] ] unless amounts[key].zero?
    end
  end

  def range_link_classes(option)
    class_names("inline-flex min-h-9 items-center rounded-md px-3 text-sm font-medium",
                option == @days ? "bg-ink text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-700 hover:bg-stone-100 dark:text-slate-200 dark:hover:bg-slate-800")
  end
end
