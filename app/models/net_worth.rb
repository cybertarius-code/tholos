# Patrimonio neto del hogar (PRD-F5 §5)
module NetWorth
  # Las clases del desglose, en orden. Todas suman con su signo: los pasivos ya
  # son negativos en Tholos.
  CLASSIFICATIONS = %w[ cash investments assets liabilities ].freeze

  # Una partida: una cuenta, una posición o un bien. `valued` es false cuando
  # falta el precio o el valor (cuenta como 0, con aviso). `exclusion` dice por
  # qué no suma: :setting (fuera del patrimonio) o :currency (en otra moneda y
  # sin tipo de cambio). Si se ha convertido, original_* es lo que había antes.
  Line = Data.define(:item, :label, :classification, :amount_cents, :currency, :valued, :exclusion, :original_cents, :original_currency) do
    def initialize(original_cents: nil, original_currency: nil, **attributes)
      super
    end

    def converted? = !original_currency.nil?

    def converted(converter, to)
      return with(exclusion: :currency) unless converter.convertible?(currency)

      with(amount_cents: converter.convert(amount_cents, from: currency), currency: to, original_cents: amount_cents, original_currency: currency)
    end
  end

  def self.calculate(household, on: Date.current)
    Calculation.new(household, on: on)
  end
end
