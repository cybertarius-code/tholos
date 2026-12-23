module ReportsHelper
  # Pestañas Mes / Año: el mes que se ve y su año. Desde el año, su diciembre
  # (o el mes en curso si es el año actual)
  def report_tabs(month)
    [ [ :monthly, monthly_report_path(month.strftime("%Y-%m")) ], [ :yearly, yearly_report_path(month.year) ] ]
  end

  def report_month_for(year)
    year == Date.current.year ? Date.current.beginning_of_month : Date.new(year, 12)
  end

  def report_money(cents, currency)
    MoneyComponent.new(cents: cents, currency: currency).formatted_amount
  end

  # "USD, ingresos 2.000,00 $ y gastos 12,00 $"
  def report_currency_amounts(currencies)
    currencies.map do |code, totals|
      t("reports.other_currency", currency: code, income: report_money(totals[:income], code), expense: report_money(totals[:expense], code))
    end.to_sentence
  end

  # "Cine", "Ocio (general)" o "Sin categoría"
  def report_row_name(row)
    return t("reports.uncategorized") if row.uncategorized?
    return t("reports.general", name: row.category.name) if row.general

    row.category.name
  end

  # Color del donut y del punto de la tabla: el de la categoría
  def report_row_color(row)
    "--color-cat-#{row.uncategorized? ? "slate" : row.category.color}"
  end

  def report_percent(value)
    value.nil? ? "—" : number_to_percentage(value, precision: 0)
  end

  # "+120,00 € (+12 %) frente a octubre"; en la tasa de ahorro, en puntos
  def report_variation(report, figure)
    month = l(report.previous.month, format: :month_year)
    if figure == :savings_rate
      return t("reports.monthly.variation_none", month: month) if report.savings_rate.nil? || report.previous.savings_rate.nil?

      points = (report.savings_rate - report.previous.savings_rate).round
      return t("reports.monthly.variation_points", points: signed(points.to_s, points), month: month)
    end

    variation = report.variation(figure)
    amount = signed(report_money(variation.cents, report.currency), variation.cents)
    return t("reports.monthly.variation_amount", amount: amount, month: month) if variation.percent.nil?

    t("reports.monthly.variation", amount: amount, percent: signed(report_percent(variation.percent.round), variation.percent), month: month)
  end

  private
    def signed(text, value)
      value.positive? ? "+#{text}" : text.sub(/\A-/, "−")
    end
end
