# Informe mensual (US-0305): /informes/mensual/2026-11
module Reports
  class MonthlyController < ApplicationController
    def show
      month = Budget.parse_month(params[:month]) || raise(ActionController::RoutingError, "Mes no válido")
      @report = Reports::Monthly.new(Current.household, month)
    end
  end
end
