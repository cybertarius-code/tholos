class ComingSoonController < ApplicationController
  SECTIONS = %w[ movements goals net_worth settings ].freeze

  def show
    @section = params[:section]
    head :not_found unless SECTIONS.include?(@section)
  end
end
