module RecurringPayments
  # Calendario mensual de vencimientos (US-0202): /recurrentes/calendario?mes=2026-12
  class CalendarsController < ApplicationController
    def show
      @month = requested_month
      @upcoming = Upcoming.new(Current.household, from: @month.beginning_of_month, to: @month.end_of_month)
    end

    private
      # Un mes mal escrito vuelve al actual
      def requested_month
        Date.strptime(params[:mes].to_s, "%Y-%m")
      rescue Date::Error
        Date.current.beginning_of_month
      end
  end
end
