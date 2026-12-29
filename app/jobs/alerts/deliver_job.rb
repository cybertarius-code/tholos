# Un solo correo con los avisos nuevos de un usuario (US-0608). Sin nada nuevo,
# no se envía. El envío va dentro de la transacción que anota los avisos: si el
# correo falla no quedan anotados, y repetir el job no los manda dos veces.
module Alerts
  class DeliverJob < ApplicationJob
    include MailRetries

    def perform(user)
      alerts = NotificationPreference.enabled.daily.where(user_id: user.id).includes(:household).order(:household_id, :id)
        .flat_map { |preference| Detector.new(preference).alerts }

      AlertDelivery.transaction do
        fresh = AlertDelivery.claim(user, alerts)
        AlertsMailer.daily(user, fresh).deliver_now if fresh.any?
      end
    end
  end
end
