# Un aviso ya enviado a un usuario (US-0608): el índice único impide repetirlo.
# period: la fecha del vencimiento, o el primer día del mes o de la semana.
class AlertDelivery < ApplicationRecord
  belongs_to :user

  # Anota los avisos y devuelve solo los que no se habían enviado. Dentro de la
  # transacción del envío: si el correo falla, no quedan anotados.
  def self.claim(user, alerts)
    return [] if alerts.empty?

    rows = alerts.map do |alert|
      { user_id: user.id, kind: alert.kind, subject_type: alert.subject.class.name, subject_id: alert.subject.id, period: alert.period }
    end
    claimed = insert_all(rows, returning: %w[ kind subject_type subject_id period ], unique_by: :index_alert_deliveries_once).rows.to_set
    alerts.select { |alert| claimed.delete?([ alert.kind, alert.subject.class.name, alert.subject.id, alert.period ]) }
  end
end
