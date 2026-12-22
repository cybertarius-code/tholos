# Posiciones de inversión: la tabla del hogar (US-0503), en
# /patrimonio/inversiones, y el detalle con sus operaciones (US-0502) y su
# precio (US-0504)
class HoldingsController < ApplicationController
  def index
    summaries = Holding::Summary.for_household(Current.household)
    @open, @closed = summaries.partition { |summary| summary.holding.open? }
    @totals = Holding::Summary.totals(@open)
  end

  def show
    @holding = Current.household.holdings.includes(:account, :security).find(params[:id])
    @trades = @holding.trades.chronological.to_a
    # Histórico de precios del valor (US-0504): el último hasta hoy es el precio actual
    @prices = Price.where(security_id: @holding.security_id).recent_first.to_a
    current = @prices.find { |price| price.date <= Date.current }
    @summary = Holding::Summary.new(@holding, @trades, current)
  end
end
