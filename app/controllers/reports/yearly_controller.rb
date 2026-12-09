# Informe anual (US-0306): /informes/anual/2027
module Reports
  class YearlyController < ApplicationController
    def show
      @report = Reports::Yearly.new(Current.household, params[:year])
    end
  end
end
