class ComingSoonController < ApplicationController
  SECTIONS = %w[ movements settings ].freeze

  def show
    @section = params[:section]
    head :not_found unless SECTIONS.include?(@section)
  end
end
