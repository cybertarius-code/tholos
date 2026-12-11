# Posiciones de inversión (US-0502): detalle con sus cifras y sus operaciones
class HoldingsController < ApplicationController
  def show
    @holding = Current.household.holdings.includes(:account, :security).find(params[:id])
    @trades = @holding.trades.chronological.to_a
    @position = @holding.position(@trades)
  end
end
