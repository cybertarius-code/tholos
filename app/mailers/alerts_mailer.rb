# Avisos por email (US-0608). Llevan importes y nombres, nunca números de cuenta.
class AlertsMailer < ApplicationMailer
  helper :alerts

  # alerts: los nuevos, de uno o varios hogares (Alerts::Alert)
  def daily(user, alerts)
    @groups = NotificationPreference::DAILY_KINDS.filter_map do |kind|
      list = alerts.select { |alert| alert.kind == kind }
      [ kind, list ] if list.any?
    end
    @unsubscribe_url = unsubscription_url(NotificationPreference.unsubscribe_token(user))
    subject = alerts.one? ? helpers.alert_title(alerts.first) : t(".subject", count: alerts.size)

    deliver_to(user, subject)
  end

  private
    # Baja con un clic desde el propio cliente de correo (RFC 8058)
    def deliver_to(user, subject)
      headers["List-Unsubscribe"] = "<#{@unsubscribe_url}>"
      headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
      mail to: user.email_address, subject: subject
    end

    def helpers
      ApplicationController.helpers
    end
end
