# Solo deja pasar a quien administra el servidor: la sesión del usuario cuyo email
# es el que recibe los errores (US-0708). Para los demás, la ruta no existe.
class OperatorConstraint
  def self.matches?(request)
    operator = ENV["SOLIDERRORS_EMAIL_TO"].to_s.strip.downcase
    session_id = request.cookie_jar.signed[:session_id]
    return false if operator.blank? || session_id.blank?

    Session.includes(:user).find_by(id: session_id)&.user&.email_address == operator
  end
end
