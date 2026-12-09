class DashboardController < ApplicationController
  UPCOMING_DAYS = [ 7, 30 ].freeze

  def show
    @days = params[:dias].to_i.presence_in(UPCOMING_DAYS) || UPCOMING_DAYS.first
    # El conmutador 7 / 30 días solo recarga su tarjeta: el resto no hace falta
    @overview = DashboardOverview.new(Current.household) unless turbo_frame_request?
    @upcoming = RecurringPayments::Upcoming.new(Current.household, to: Date.current + @days,
                                                accounts: @overview&.accounts, categories: @overview&.categories)
  end
end
