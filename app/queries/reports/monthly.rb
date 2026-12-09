# Informe mensual (US-0305): las cifras y el desglose de Reports::Period para
# un mes, con la variación de cada cifra frente al mes anterior.
module Reports
  class Monthly < Period
    # Diferencia con el mes anterior; percent nil si el anterior era 0
    Variation = Data.define(:cents, :percent)

    attr_reader :month

    def initialize(household, month, categories: nil)
      @month = month.to_date.beginning_of_month
      super(household, @month.all_month, categories: categories)
    end

    def previous
      @previous ||= self.class.new(household, month.prev_month, categories: categories)
    end

    # Variación de una cifra respecto al mes anterior: variation(:income_cents)
    def variation(figure)
      current = public_send(figure)
      before = previous.public_send(figure)
      return if current.nil? || before.nil?

      delta = current - before
      Variation.new(delta, before.zero? ? nil : Rational(delta * 100, before.abs))
    end
  end
end
