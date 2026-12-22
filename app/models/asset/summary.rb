# Un bien con su valor actual y su neto (US-0505). Sin precio de compra sale
# "sin valor" y vale 0 en el patrimonio (PRD-F5 §5).
class Asset::Summary
  attr_reader :asset, :loan_balance_cents

  delegate :currency, :loan_account, to: :asset

  # Bienes (con loan_account cargada) y el saldo de sus préstamos, en lote
  def self.for(assets, on: Date.current)
    loans = assets.filter_map(&:loan_account).uniq
    balances = loans.any? ? Account.balances_for(loans, on: on) : {}
    assets.map { |asset| new(asset, loan_balance_cents: balances[asset.loan_account_id]&.first) }
  end

  # loan_balance_cents: saldo del préstamo, negativo mientras haya deuda
  def initialize(asset, loan_balance_cents: nil)
    @asset = asset
    @loan_balance_cents = loan_balance_cents
  end

  def valued?
    !asset.purchase_price_cents.nil?
  end

  def value_cents
    asset.purchase_price_cents.to_i
  end

  # Valor menos la deuda pendiente: solo informativo, la deuda ya está en los pasivos
  def net_cents
    value_cents + loan_balance_cents.to_i
  end
end
