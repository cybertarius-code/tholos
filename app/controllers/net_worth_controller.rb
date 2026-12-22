# Resumen del patrimonio (US-0507), en /patrimonio
class NetWorthController < ApplicationController
  def show
    @net_worth = NetWorth.calculate(Current.household)
    # La gráfica (US-0509, ?rango=) y la variación frente al último snapshot (US-0508)
    @history = NetWorth::History.new(Current.household, range: params[:rango])
  end
end
