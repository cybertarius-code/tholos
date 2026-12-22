module TransfersHelper
  # Cuentas abiertas; al editar, también las de los dos lados aunque estén cerradas
  def transfer_account_options(transfer)
    current_ids = [ transfer.outflow&.account_id, transfer.inflow&.account_id ].compact
    Current.household.accounts.ordered.to_a
      .select { |account| account.open? || current_ids.include?(account.id) }
      .map { |account| [ "#{account.name} (#{account.currency})", account.id, { data: { currency: account.currency } } ] }
  end

  # "1 USD = 0,93 EUR": el cambio aplicado entre los dos importes
  def transfer_rate(transfer)
    exchange_rate_text(transfer.rate, from: transfer.currency, to: transfer.to_currency) if transfer.rate
  end

  # Bajo un lado de una transferencia entre monedas: el importe del otro lado y
  # el cambio (US-0611). nil con la misma moneda.
  def transfer_exchange(leg)
    return unless leg.transfer?

    other = leg.transfer&.counterpart_of(leg)
    return if other.nil? || other.currency == leg.currency

    outflow, inflow = leg.amount_cents.negative? ? [ leg, other ] : [ other, leg ]
    sent = Money.new(outflow.amount_cents.abs, outflow.currency)
    received = Money.new(inflow.amount_cents, inflow.currency)
    amount = MoneyComponent.new(cents: other.amount_cents.abs, currency: other.currency).formatted_amount
    "#{amount} · #{exchange_rate_text(received.to_d / sent.to_d, from: outflow.currency, to: inflow.currency)}"
  end

  def exchange_rate_text(rate, from:, to:)
    value = number_with_precision(rate, precision: 5, significant: true, strip_insignificant_zeros: true, delimiter: ".", separator: ",")
    t("transfers.rate", from: from, to: to, rate: value)
  end
end
