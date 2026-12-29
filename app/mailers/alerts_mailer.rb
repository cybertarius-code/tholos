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

  # El resumen de la semana (US-0614). Su baja no toca los demás avisos.
  def weekly_summary(preference, summary)
    @summary = summary
    @unsubscribe_url = unsubscription_url(NotificationPreference.unsubscribe_token(preference))

    deliver_to(preference.user, t(".subject", from: l(summary.week.first, format: :day_month), to: l(summary.week.last, format: :day_month)))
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
