# El resumen de un usuario en un hogar (US-0614), una vez por semana aunque el
# job se repita, y sin darlo por enviado si el correo falla (como DeliverJob)
module Alerts
  class DeliverSummaryJob < ApplicationJob
    include MailRetries

    def perform(preference)
      # Pudo darse de baja mientras el envío esperaba
      preference = NotificationPreference.enabled.includes(:user, :household).find_by(id: preference.id)
      return unless preference

      summary = WeeklySummary.new(preference.household)
      AlertDelivery.transaction do
        AlertsMailer.weekly_summary(preference, summary).deliver_now if AlertDelivery.claim(preference.user, [ summary.alert ]).any?
      end
    end
  end
end
