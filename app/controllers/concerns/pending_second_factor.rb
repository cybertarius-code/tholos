# Entre la contraseña y el código (US-0709): un apunte de 10 minutos en la sesión
# del navegador, que va cifrada. No abre ninguna página.
module PendingSecondFactor
  PENDING_TIME = 10.minutes

  private
    def ask_second_factor_for(user)
      session.delete(:second_factor)
      return false unless user.two_factor_enabled?

      session[:second_factor] = { "user_id" => user.id, "expires_at" => PENDING_TIME.from_now.to_i, "password" => password_mark(user) }
      true
    end

    # Quien acertó la contraseña hace menos de 10 minutos, si no ha cambiado desde entonces
    def pending_second_factor_user
      pending = session[:second_factor] or return
      return if pending["expires_at"].to_i <= Time.current.to_i

      user = User.find_by(id: pending["user_id"])
      user if user && user.two_factor_enabled? && password_mark(user) == pending["password"]
    end

    def password_mark(user)
      user.password_salt.last(10)
    end
end
