# Posiciones de inversión (US-0502): detalle con sus cifras y sus operaciones
class HoldingsController < ApplicationController
  def show
    @holding = Current.household.holdings.includes(:account, :security).find(params[:id])
    @trades = @holding.trades.chronological.to_a
    @position = @holding.position(@trades)
    # Histórico de precios del valor (US-0504): el último es el precio actual
    @prices = Price.where(security_id: @holding.security_id).recent_first.to_a
  end
end
