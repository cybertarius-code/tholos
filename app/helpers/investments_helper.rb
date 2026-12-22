# Inversiones (PRD-F5): cantidades, precios unitarios y opciones de los formularios
module InvestmentsHelper
  # "10", "0,5", "1.234,00012345": hasta 8 decimales, sin ceros de más
  def investment_quantity(quantity)
    number_with_precision(quantity, precision: Trade::QUANTITY_SCALE, strip_insignificant_zeros: true,
                                    delimiter: ".", separator: ",")
  end

  # Precio por unidad (céntimos con decimales) con la moneda: "95,00 €"
  def investment_unit_price(cents, currency)
    return if cents.nil?

    MoneyComponent.new(cents: cents.round, currency: currency).formatted_amount
  end

  # ROI con signo y color: "+6,3 %", "−2,1 %"; sin ROI, una raya
  def investment_roi(roi)
    return tag.span("—", class: "text-slate-600 dark:text-slate-400") if roi.nil?

    percent = number_with_precision((roi * 100).abs, precision: 1, delimiter: ".", separator: ",")
    sign = if roi.positive? then "+" elsif roi.negative? then "−" end
    tag.span("#{sign}#{percent} %", class: class_names("tabular-nums", roi.positive? ? "text-income" : (roi.negative? ? "text-expense" : "text-ink")))
  end

  # Pestañas de Patrimonio (PRD-F5 §6). El resumen llega en US-0507
  NET_WORTH_TABS = { investments: :holdings_path, assets: :net_worth_assets_path, securities: :securities_path }.freeze

  def net_worth_tabs(current)
    tag.nav(aria: { label: t("holdings.tabs.label") }, class: "mt-4 flex border-b border-line") do
      safe_join(NET_WORTH_TABS.map do |tab, path|
        link_to t("holdings.tabs.#{tab}"), public_send(path), aria: (tab == current ? { current: "page" } : {}),
          class: class_names("-mb-px inline-flex min-h-11 flex-1 items-center justify-center whitespace-nowrap border-b-2 px-1 text-sm font-medium sm:flex-none sm:px-3",
                             tab == current ? "border-ink text-ink dark:border-slate-100 dark:text-slate-100" : "border-transparent text-slate-600 hover:text-ink dark:text-slate-400 dark:hover:text-slate-100")
      end)
    end
  end

  def trade_account_options(accounts)
    accounts.map { |account| [ "#{account.name} (#{account.currency})", account.id ] }
  end

  def trade_security_options(securities)
    securities.map { |security| [ "#{security.label} · #{security.currency}", security.id ] }
  end
end
