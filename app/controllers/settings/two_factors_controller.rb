module Settings
  # Activar y desactivar la verificación en dos pasos (US-0709)
  class TwoFactorsController < ApplicationController
    # El QR y los códigos de recuperación no se quedan en ninguna caché
    before_action { no_store }

    def show
      Current.user.prepare_two_factor! unless Current.user.two_factor_enabled?
    end

    def create
      @recovery_codes = Current.user.enable_two_factor!(params[:otp_code])
      # Sin redirección: los códigos de recuperación solo existen en esta respuesta
      return render :recovery_codes if @recovery_codes

      redirect_to settings_two_factor_path, error: locked_message || t(".invalid")
    end

    def destroy
      if Current.user.authenticate(params[:password].to_s) && Current.user.use_second_factor!(params[:otp_code])
        Current.user.disable_two_factor!
        redirect_to settings_sessions_path, success: t(".success"), status: :see_other
      else
        redirect_to settings_two_factor_path, error: locked_message || t(".invalid"), status: :see_other
      end
    end

    private
      def locked_message
        t("sessions.second_factors.create.locked") if Current.user.second_factor_locked?
      end
  end
end
