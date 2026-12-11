module Securities
  # Precios manuales de un valor (US-0504). Registrar un precio en una fecha que
  # ya tiene uno lo corrige (uno por valor y día).
  class PricesController < ApplicationController
    before_action :set_security

    def create
      @price = (price_date && @security.prices.find_by(date: price_date)) || @security.prices.new
      @price.assign_attributes(price_params)

      if @price.save
        redirect_to security_path(@security), success: t(".success")
      else
        load_page
        render "securities/show", status: :unprocessable_content
      end
    end

    def destroy
      @security.prices.find(params[:id]).destroy!
      redirect_to security_path(@security), success: t(".success"), status: :see_other
    end

    private
      def set_security
        @security = Current.household.securities.find(params[:security_id])
      end

      def load_page
        @prices = @security.prices.recent_first.to_a.reject(&:new_record?)
        @holdings = @security.holdings.includes(:account).to_a
      end

      def price_date
        @price_date ||= Date.iso8601(price_params[:date].to_s)
      rescue Date::Error
        nil
      end

      def price_params
        params.expect(price: %i[ date price_input ])
      end
  end
end
