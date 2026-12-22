# Patrimonio neto (PRD-F5 §6)
module NetWorthHelper
  def net_worth_money(cents, currency)
    MoneyComponent.new(cents: cents, currency: currency).formatted_amount
  end

  # "+1.200,00 € (+3,2 %) desde el 30 nov 2026"; sin porcentaje si se partía de cero o de deuda
  def net_worth_variation(net_worth, previous)
    change = net_worth.net_worth_cents - previous.net_worth_cents
    sign = change.positive? ? "+" : ""
    amount = "#{sign}#{net_worth_money(change, net_worth.currency)}"
    if previous.net_worth_cents.positive?
      percent = number_with_precision(change.to_d * 100 / previous.net_worth_cents, precision: 1, delimiter: ".", separator: ",")
      amount += " (#{sign}#{percent.sub("-", "−")} %)"
    end
    safe_join([ tag.span(amount, class: class_names("font-medium tabular-nums", "text-income": change.positive?, "text-expense": change.negative?)),
                " ", t("net_worth.show.since", date: l(previous.date, format: :short)) ])
  end

  # Áreas de la gráfica (US-0509), apiladas en este orden. Efectivo y pasivos
  # parten de cero; inversiones y bienes, de la clase anterior.
  NET_WORTH_AREAS = {
    "cash" => { color: "--color-cat-teal", fill: "origin" }, "investments" => { color: "--color-cat-plum", fill: "-1" },
    "assets" => { color: "--color-cat-gold", fill: "-1" }, "liabilities" => { color: "--color-cat-red", fill: "origin" }
  }.freeze

  def net_worth_chart_areas(history)
    return [] unless history.composition?

    NET_WORTH_AREAS.map do |classification, style|
      { label: t("net_worth.classifications.#{classification}"), data: history.points.map { |point| point.composition&.fetch(classification) }, **style }
    end
  end

  def net_worth_range_link(range, current:)
    link_to t("net_worth.history.ranges.#{range}"),
      net_worth_path(rango: (range unless range == NetWorth::History::DEFAULT_RANGE), anchor: "evolucion"),
      aria: (current ? { current: "page" } : {}),
      class: class_names("inline-flex min-h-9 items-center rounded-full border px-3 text-sm font-medium",
                         current ? "border-ink bg-ink text-white dark:border-slate-100 dark:bg-slate-100 dark:text-slate-900" : "border-line text-ink hover:bg-stone-50 dark:text-slate-100 dark:hover:bg-slate-800")
  end

  # Ficha de la cuenta, la posición o el bien de una partida
  def net_worth_item_path(item)
    case item
    when Account then account_path(item)
    when Holding then holding_path(item)
    when Asset then net_worth_asset_path(item)
    end
  end
end
