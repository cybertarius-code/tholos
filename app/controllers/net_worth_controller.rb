# Resumen del patrimonio (US-0507), en /patrimonio
class NetWorthController < ApplicationController
  def show
    @net_worth = NetWorth.calculate(Current.household)
  end
end
