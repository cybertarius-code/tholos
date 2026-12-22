# Resumen del patrimonio (US-0507), en /patrimonio
class NetWorthController < ApplicationController
  def show
    @net_worth = NetWorth.calculate(Current.household)
    # Para la variación (US-0508): el último anterior a hoy, en la misma moneda
    @previous = Current.household.net_worth_snapshots.where(currency: @net_worth.currency, date: ...Date.current).recent_first.first
  end
end
