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

  # Ficha de la cuenta, la posición o el bien de una partida
  def net_worth_item_path(item)
    case item
    when Account then account_path(item)
    when Holding then holding_path(item)
    when Asset then net_worth_asset_path(item)
    end
  end
end
