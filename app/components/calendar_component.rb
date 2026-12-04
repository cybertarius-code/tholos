# Calendario mensual de vencimientos (US-0202), sin gema (PRD-F2 §6). En
# pantallas anchas, rejilla de lunes a domingo; en móvil, que no cabe, lista de
# los días con vencimientos.
class CalendarComponent < ViewComponent::Base
  def initialize(month:, items_by_date:, today: Date.current)
    @month = month.beginning_of_month
    @items_by_date = items_by_date
    @today = today
  end

  def weeks
    first = @month.beginning_of_week(:monday)
    last = @month.end_of_month.end_of_week(:monday)
    (first..last).each_slice(7).to_a
  end

  # Lunes primero: abbr_day_names empieza en domingo
  def day_names
    I18n.t("date.abbr_day_names").rotate(1)
  end

  def title
    l(@month, format: "%B %Y").upcase_first
  end

  def items_on(day)
    @items_by_date.fetch(day, [])
  end

  def days_with_items
    @items_by_date.keys.select { |day| day.month == @month.month && day.year == @month.year }.sort
  end

  def previous_month
    @month.prev_month.strftime("%Y-%m")
  end

  def next_month
    @month.next_month.strftime("%Y-%m")
  end

  def day_classes(day)
    class_names("h-24 border-b border-r border-line p-1.5 align-top",
                day.month == @month.month ? "bg-surface dark:bg-slate-900" : "bg-stone-50 text-slate-400 dark:bg-slate-950 dark:text-slate-600")
  end

  def day_number_classes(day)
    class_names("inline-flex size-6 items-center justify-center rounded-full text-xs font-medium",
                day == @today ? "bg-ink text-white dark:bg-slate-100 dark:text-slate-900" : nil)
  end
end
