# Una posición con su precio actual (US-0503): cantidad, coste medio, coste
# total, precio, valor de mercado, G/P y ROI (G/P / coste). Sin precio, la
# posición sale "sin precio" y no tiene valor (PRD-F5 §5).
class Holding::Summary
  # Totales de una moneda, sin conversión hasta F6. Valor, G/P y ROI solo de
  # las posiciones con precio (la vista enseña su coste, priced_cost_cents);
  # las demás se cuentan aparte.
  Totals = Data.define(:currency, :cost_cents, :value_cents, :gain_cents, :priced_cost_cents, :unpriced) do
    def roi
      gain_cents.to_d / priced_cost_cents if priced_cost_cents.positive?
    end
  end

  attr_reader :holding, :position, :price

  delegate :quantity, :cost_cents, :average_cost_cents, :realized_gain_cents, :sold?, :gain_cents_for, to: :position
  delegate :currency, :account, :security, to: :holding

  # Todas las posiciones del hogar con sus operaciones y el último precio de
  # cada valor, en un número fijo de consultas
  def self.for_household(household, on: Date.current)
    holdings = household.holdings.includes(:account, :security).to_a
    trades = Trade.where(holding_id: holdings.map(&:id)).chronological.to_a.group_by(&:holding_id)
    prices = Price.latest_for(holdings.map(&:security_id).uniq, on: on)
    holdings.map { |holding| new(holding, trades.fetch(holding.id, []), prices[holding.security_id]) }
      .sort_by { |summary| [ summary.security.name.downcase, summary.account.name.downcase ] }
  end

  def self.totals(summaries)
    summaries.group_by(&:currency).sort.map do |currency, in_currency|
      priced = in_currency.select(&:priced?)
      Totals.new(currency: currency, cost_cents: in_currency.sum(&:cost_cents), value_cents: priced.sum(&:market_value_cents),
                 gain_cents: priced.sum(&:gain_cents), priced_cost_cents: priced.sum(&:cost_cents),
                 unpriced: in_currency.size - priced.size)
    end
  end

  def initialize(holding, trades, price)
    @holding = holding
    @position = holding.position(trades)
    @price = price
  end

  def priced?
    !price.nil?
  end

  def market_value_cents
    (quantity * price.price_cents).round if priced?
  end

  def gain_cents
    market_value_cents - cost_cents if priced?
  end

  def roi
    gain_cents.to_d / cost_cents if priced? && cost_cents.positive?
  end
end
