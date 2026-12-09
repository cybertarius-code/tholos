# Informe anual (US-0306): /informes/anual/2027
module Reports
  class YearlyController < ApplicationController
    def show
      @report = Reports::Yearly.new(Current.household, params[:year])

      respond_to do |format|
        format.html
        # US-0309
        format.csv do
          send_data Reports::CsvExport.new(@report, title: @report.year.to_s).to_csv,
                    filename: "tholos-informe-#{@report.year}.csv", type: "text/csv; charset=utf-8"
        end
      end
    end
  end
end
