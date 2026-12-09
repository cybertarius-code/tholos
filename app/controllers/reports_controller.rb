# Informes (US-0305): /informes lleva al informe del mes en curso
class ReportsController < ApplicationController
  def index
    redirect_to monthly_report_path(Date.current.strftime("%Y-%m"))
  end
end
