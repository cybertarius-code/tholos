# Patrimonio neto del hogar (PRD-F5 §5)
module NetWorth
  # Las clases del desglose, en orden. Todas suman con su signo: los pasivos ya
  # son negativos en Tholos.
  CLASSIFICATIONS = %w[ cash investments assets liabilities ].freeze

  # Una partida: una cuenta, una posición o un bien. `valued` es false cuando
  # falta el precio o el valor (cuenta como 0, con aviso). `exclusion` dice por
  # qué no suma: :setting (fuera del patrimonio) o :currency (otra moneda).
  Line = Data.define(:item, :label, :classification, :amount_cents, :currency, :valued, :exclusion)

  def self.calculate(household, on: Date.current)
    Calculation.new(household, on: on)
  end
end
