class PasswordsController < ApplicationController
  layout "public"

  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[ edit update ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_password_path, error: t("passwords.create.rate_limit") }

  def new
  end

  def create
    if user = User.find_by(email_address: params[:email_address])
      PasswordsMailer.reset(user).deliver_later
    end

    redirect_to new_session_path, info: t("passwords.create.email_sent")
  end

  def edit
  end

  def update
    if @user.update(params.permit(:password, :password_confirmation))
      Session.where(user_id: @user.id).destroy_all
      redirect_to new_session_path, success: t("passwords.update.success")
    else
      redirect_to edit_password_path(params[:token]), error: t("passwords.update.failure")
    end
  end

  private
    def set_user_by_token
      @user = User.find_by_password_reset_token!(params[:token])
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      redirect_to new_password_path, error: t("passwords.update.invalid_link")
    end
end
