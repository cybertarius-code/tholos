module RecurringPayments
  # Coste mensual y anual de los recurrentes (US-0206): /recurrentes/resumen
  class SummariesController < ApplicationController
    def show
      @summary = Summary.new(Current.household)
    end
  end
end
