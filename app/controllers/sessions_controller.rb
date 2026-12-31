class SessionsController < ApplicationController
  include PendingSecondFactor

  layout "public"

  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: t("sessions.create.rate_limit") }

  def new
  end

  def create
    if user = User.authenticate_by(params.permit(:email_address, :password))
      # Con los dos pasos activados todavía no ha entrado: falta el código (US-0709)
      return redirect_to(session_second_factor_path) if ask_second_factor_for(user)

      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: t("sessions.create.invalid_credentials")
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other, success: t("sessions.destroy.success")
  end
end
