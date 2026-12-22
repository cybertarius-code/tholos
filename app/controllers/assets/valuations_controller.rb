module Assets
  # Valoraciones de un bien (US-0506). Registrar una en una fecha que ya tiene
  # otra la corrige (una por bien y día).
  class ValuationsController < ApplicationController
    before_action :set_asset

    def create
      @valuation = (valuation_date && @asset.valuations.find_by(date: valuation_date)) || @asset.valuations.new
      @valuation.assign_attributes(valuation_params)

      if @valuation.save
        redirect_to net_worth_asset_path(@asset), success: t(".success")
      else
        @summary = Asset::Summary.for([ @asset ]).first
        @valuations = Valuation.where(asset_id: @asset.id).recent_first.to_a
        render "assets/show", status: :unprocessable_content
      end
    end

    def destroy
      @asset.valuations.find(params[:id]).destroy!
      redirect_to net_worth_asset_path(@asset), success: t(".success"), status: :see_other
    end

    private
      def set_asset
        @asset = Current.household.assets.includes(:loan_account).find(params[:net_worth_asset_id])
      end

      def valuation_date
        @valuation_date ||= Date.iso8601(valuation_params[:date].to_s)
      rescue Date::Error
        nil
      end

      def valuation_params
        params.expect(valuation: %i[ date value_input ])
      end
  end
end
