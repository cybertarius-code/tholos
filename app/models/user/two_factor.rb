# Verificación en dos pasos con una app de códigos (TOTP), US-0709.
module User::TwoFactor
  extend ActiveSupport::Concern

  ISSUER = "Tholos"
  # Un código recién caducado todavía vale: da tiempo a escribirlo
  DRIFT = 15
  MAX_FAILURES = 5
  LOCK_TIME = 15.minutes
  RECOVERY_CODES = 10
  RECOVERY_LENGTH = 16
  # Sin las letras y cifras que se confunden al copiar (i, l, o, u, 0, 1)
  RECOVERY_ALPHABET = [ *"a".."z", *"2".."9" ] - %w[ i l o u ]

  included do
    encrypts :otp_secret
  end

  def two_factor_enabled?
    otp_enabled_at.present?
  end

  # El secreto de una activación a medias se conserva: recargar la página no invalida el QR ya escaneado
  def prepare_two_factor!
    update!(otp_secret: ROTP::Base32.random) if otp_secret.blank?
  end

  def two_factor_uri
    totp.provisioning_uri(email_address)
  end

  # Devuelve los códigos de recuperación, que solo se ven aquí; nil si el código no vale
  def enable_two_factor!(code)
    with_lock do
      next if two_factor_enabled? || otp_secret.blank? || !attempt { use_otp(code) }

      codes = Array.new(RECOVERY_CODES) { SecureRandom.alphanumeric(RECOVERY_LENGTH, chars: RECOVERY_ALPHABET) }
      update!(otp_enabled_at: Time.current, otp_recovery_digests: codes.map { |recovery| digest(recovery) })
      codes
    end
  end

  # Un código de la app o uno de recuperación; los dos se gastan al usarlos. Con la
  # fila bloqueada: dos peticiones a la vez no gastan el mismo ni se saltan el límite.
  def use_second_factor!(code)
    with_lock { two_factor_enabled? && attempt { use_otp(code) || use_recovery_code(code) } }
  end

  def disable_two_factor!
    update!(otp_secret: nil, otp_enabled_at: nil, otp_last_used_at: nil, otp_recovery_digests: [])
  end

  # Tras cinco códigos incorrectos seguidos, vengan de donde vengan
  def second_factor_locked?
    Rails.cache.read(failures_key).to_i >= MAX_FAILURES
  end

  private
    def totp
      ROTP::TOTP.new(otp_secret, issuer: ISSUER)
    end

    def attempt
      return false if second_factor_locked?

      if yield
        Rails.cache.delete(failures_key)
        true
      else
        # Cada fallo vuelve a empezar la cuenta de los 15 minutos
        Rails.cache.write(failures_key, Rails.cache.read(failures_key).to_i + 1, expires_in: LOCK_TIME)
        false
      end
    end

    def failures_key
      "second_factor_failures/#{id}"
    end

    def use_otp(code)
      used_at = totp.verify(code.to_s.gsub(/\s/, ""), drift_behind: DRIFT, after: otp_last_used_at, at: Time.current.to_time)
      used_at.present? && update!(otp_last_used_at: Time.zone.at(used_at))
    end

    def use_recovery_code(code)
      remaining = otp_recovery_digests - [ digest(code) ]
      remaining.size < otp_recovery_digests.size && update!(otp_recovery_digests: remaining)
    end

    # Se enseñan en grupos de cuatro: sin guiones, espacios ni mayúsculas son el mismo
    def digest(code)
      Digest::SHA256.hexdigest(code.to_s.downcase.gsub(/[^a-z0-9]/, ""))
    end
end
