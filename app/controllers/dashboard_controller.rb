class DashboardController < ApplicationController
  UPCOMING_DAYS = [ 7, 30 ].freeze

  def show
    @days = params[:dias].to_i.presence_in(UPCOMING_DAYS) || UPCOMING_DAYS.first
    @upcoming = RecurringPayments::Upcoming.new(Current.household, to: Date.current + @days)
  end
end
