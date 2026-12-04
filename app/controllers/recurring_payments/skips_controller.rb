module RecurringPayments
  # Saltar una ocurrencia (US-0205) desde la tarjeta de vencimientos, el
  # calendario o la ficha del pago. Vuelve a la página de la que viene.
  class SkipsController < ApplicationController
    def create
      payment = Current.household.recurring_payments.find(params[:recurring_payment_id])
      day = Date.iso8601(params[:date].to_s)

      if payment.skippable?(day)
        payment.skip!(day)
        redirect_back_or_to dashboard_path, success: t(".success", name: payment.name, date: l(day, format: :long))
      else
        redirect_back_or_to dashboard_path, error: t(".not_skippable")
      end
    rescue Date::Error
      raise ActionController::BadRequest, "Fecha no válida"
    end
  end
end
