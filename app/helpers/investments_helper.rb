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

  def trade_account_options(accounts)
    accounts.map { |account| [ "#{account.name} (#{account.currency})", account.id ] }
  end

  def trade_security_options(securities)
    securities.map { |security| [ "#{security.label} · #{security.currency}", security.id ] }
  end
end
