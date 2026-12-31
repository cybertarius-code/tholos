module Sessions
  # Segundo paso al entrar: el código de la app o uno de recuperación (US-0709)
  class SecondFactorsController < ApplicationController
    include PendingSecondFactor

    layout "public"

    allow_unauthenticated_access
    before_action :set_user

    def show
    end

    def create
      if @user.use_second_factor!(params[:otp_code])
        session.delete(:second_factor)
        start_new_session_for @user
        redirect_to after_authentication_url
      else
        redirect_to session_second_factor_path, error: @user.second_factor_locked? ? t(".locked") : t(".invalid")
      end
    end

    private
      def set_user
        @user = pending_second_factor_user
        redirect_to new_session_path, error: t("sessions.second_factors.expired") unless @user
      end
  end
end
