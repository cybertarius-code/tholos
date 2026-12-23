# Patrimonio de un hogar en una fecha (US-0507): lo usan el resumen y los
# snapshots, en la moneda base. Lo que está en otra moneda se convierte con el
# último tipo de cambio hasta esa fecha (US-0613). Lo que no tiene tipo y lo
# marcado para no contar van en `excluded`, en su moneda.
#
# - cash: saldo de las cuentas abiertas de activo, salvo las de inversión
# - investments: efectivo de las cuentas de inversión + posiciones a mercado
# - assets: valor completo de cada bien; su préstamo ya está en liabilities
# - liabilities: saldo de tarjetas y préstamos, negativo si se debe
#
# Con una fecha pasada solo cuenta lo que existía: operaciones, precios y
# valoraciones hasta ese día, cuentas ya abiertas y bienes ya comprados.
# Número fijo de consultas.
class NetWorth::Calculation
  attr_reader :household, :on, :lines, :excluded

  def initialize(household, on: Date.current)
    @household = household
    @on = on
    @accounts = household.accounts.ordered.to_a
    @excluded, @lines = convert([ *account_lines, *holding_lines, *asset_lines ]).partition(&:exclusion)
  end

  def currency
    household.base_currency
  end

  # { "cash" => céntimos, … }, con su signo
  def totals
    @totals ||= NetWorth::CLASSIFICATIONS.index_with { |name| lines_for(name).sum(&:amount_cents) }
  end

  def net_worth_cents
    totals.values.sum
  end

  # Activos y pasivos en positivo, como los guarda un snapshot: activos −
  # pasivos = patrimonio. Un descubierto que deje los activos en negativo cuenta
  # como pasivo, y una tarjeta con saldo a favor, como activo.
  def assets_cents
    [ gross_assets_cents, 0 ].max + [ totals["liabilities"], 0 ].max
  end

  def liabilities_cents
    assets_cents - net_worth_cents
  end

  def lines_for(classification)
    lines.select { |line| line.classification == classification }
  end

  # Partidas que cuentan como 0 porque les falta el precio o el valor
  def unvalued
    lines.reject(&:valued)
  end

  def empty?
    lines.empty? && excluded.empty?
  end

  private
    def gross_assets_cents
      totals.except("liabilities").values.sum
    end

    def account_lines
      open = @accounts.select { |account| account.open? && account.opening_date <= on }
      balances = Account.balances_for(open, on: on)
      open.map do |account|
        classification = if account.liability? then "liabilities" elsif account.investment? then "investments" else "cash" end
        line(account, account.name, classification, balances.fetch(account.id).first, included: account.include_in_net_worth?)
      end
    end

    # Posiciones con unidades en la fecha: `status` es el de hoy
    def holding_lines
      holdings = household.holdings.includes(:security).to_a
      quantities = Trade.quantities_for(holdings.map(&:id), on: on)
      held = holdings.select { |holding| quantities.fetch(holding.id, 0).positive? }
      prices = Price.latest_for(held.map(&:security_id).uniq, on: on)
      account_names = @accounts.to_h { |account| [ account.id, account.name ] }

      held.map do |holding|
        price = prices[holding.security_id]
        value = price ? (quantities.fetch(holding.id) * price.price_cents).round : 0
        line(holding, "#{holding.security.label} · #{account_names.fetch(holding.account_id)}", "investments", value,
             valued: !price.nil?, included: holding.include_in_net_worth?)
      end.sort_by { |holding_line| holding_line.label.downcase }
    end

    def asset_lines
      assets = household.assets.where(purchased_on: [ nil, ..on ]).ordered.to_a
      valuations = Valuation.latest_for(assets.map(&:id), on: on)
      assets.map do |asset|
        summary = Asset::Summary.new(asset, valuation: valuations[asset.id])
        line(asset, asset.name, "assets", summary.value_cents, valued: summary.valued?, included: asset.include_in_net_worth?)
      end
    end

    def line(item, label, classification, amount_cents, included:, valued: true)
      NetWorth::Line.new(item: item, label: label, classification: classification, amount_cents: amount_cents,
                         currency: item.currency, valued: valued, exclusion: (:setting unless included))
    end

    # Una consulta como mucho, y ninguna si todo lo incluido está en la moneda base
    def convert(all_lines)
      foreign = all_lines.select { |line| line.exclusion.nil? && line.currency != currency }
      converter = ExchangeRate.converter(foreign.map(&:currency), on: on, to: currency)
      converted = foreign.to_h { |line| [ line, line.converted(converter, currency) ] }
      all_lines.map { |line| converted.fetch(line, line) }
    end
end
