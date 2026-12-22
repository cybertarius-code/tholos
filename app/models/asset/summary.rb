# Un bien con su valor actual y su neto (US-0505, US-0506). El valor es el de
# la última valoración; sin valoraciones, el precio de compra; sin nada, sale
# "sin valor" y vale 0 en el patrimonio (PRD-F5 §5).
class Asset::Summary
  attr_reader :asset, :valuation, :loan_balance_cents

  delegate :currency, :loan_account, to: :asset

  # Bienes (con loan_account cargada), su última valoración y el saldo de sus
  # préstamos, en lote
  def self.for(assets, on: Date.current)
    valuations = Valuation.latest_for(assets.map(&:id), on: on)
    loans = assets.filter_map(&:loan_account).uniq
    balances = loans.any? ? Account.balances_for(loans, on: on) : {}
    assets.map { |asset| new(asset, valuation: valuations[asset.id], loan_balance_cents: balances[asset.loan_account_id]&.first) }
  end

  # loan_balance_cents: saldo del préstamo, negativo mientras haya deuda
  def initialize(asset, valuation: nil, loan_balance_cents: nil)
    @asset = asset
    @valuation = valuation
    @loan_balance_cents = loan_balance_cents
  end

  def valued?
    !(valuation || asset.purchase_price_cents).nil?
  end

  def value_cents
    (valuation&.value_cents || asset.purchase_price_cents).to_i
  end

  # Valor menos la deuda pendiente: solo informativo, la deuda ya está en los pasivos
  def net_cents
    value_cents + loan_balance_cents.to_i
  end
end
