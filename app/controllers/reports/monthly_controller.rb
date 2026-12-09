# Informe mensual (US-0305): /informes/mensual/2026-11
module Reports
  class MonthlyController < ApplicationController
    def show
      month = Budget.parse_month(params[:month]) || raise(ActionController::RoutingError, "Mes no válido")
      @report = Reports::Monthly.new(Current.household, month)

      respond_to do |format|
        format.html
        # US-0309
        format.csv do
          send_data Reports::CsvExport.new(@report, title: helpers.l(month, format: :month_year)).to_csv,
                    filename: "tholos-informe-#{month.strftime("%Y-%m")}.csv", type: "text/csv; charset=utf-8"
        end
      end
    end
  end
end
