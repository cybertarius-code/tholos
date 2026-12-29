module Alerts
  # Un aviso del correo diario (US-0608).
  # - subject: lo avisado (pago, partida o meta) y period, su fecha o su mes: lo
  #   que decide si ya se envió (AlertDelivery)
  # - currency: la de sus importes
  # - detail: lo que calcula la pantalla correspondiente, para pintarlo igual
  Alert = Data.define(:kind, :subject, :period, :currency, :detail)
end
