# Posición calculada con coste medio ponderado (PRD-F5 §5):
# - compra: cantidad += unidades; coste += importe + comisión
# - venta: coste −= coste medio × unidades vendidas (todo el coste si se
#   vende todo, sin restos de redondeo); ganancia realizada += importe −
#   comisión − ese coste. Informativa: no es un ingreso de los informes.
class Holding::Position
  attr_reader :quantity, :cost_cents, :realized_gain_cents

  # trades: ordenadas por fecha e id
  def initialize(trades)
    @quantity = BigDecimal("0")
    @cost_cents = 0
    @realized_gain_cents = 0
    @gains = {}
    @sold = false
    trades.each { |trade| apply(trade) }
  end

  # Coste medio por unidad en céntimos (BigDecimal), o nil sin unidades
  def average_cost_cents
    cost_cents.to_d / quantity unless quantity.zero?
  end

  # Ganancia realizada de una venta concreta
  def gain_cents_for(trade)
    @gains[trade.id]
  end

  def sold?
    @sold
  end

  private
    def apply(trade)
      if trade.buy?
        @quantity += trade.quantity
        @cost_cents += trade.amount_cents + trade.fee_cents
      else
        removed = trade.quantity >= @quantity ? @cost_cents : (@cost_cents * trade.quantity / @quantity).round
        @quantity -= trade.quantity
        @cost_cents -= removed
        gain = trade.amount_cents - trade.fee_cents - removed
        @gains[trade.id] = gain
        @realized_gain_cents += gain
        @sold = true
      end
    end
end
