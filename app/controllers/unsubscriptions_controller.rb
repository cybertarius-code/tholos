# Baja de los avisos desde un correo (US-0608), sin sesión: la autoridad es el
# enlace firmado (KB-0007). El GET solo pregunta, porque los antivirus y los
# clientes de correo abren los enlaces; apaga el POST, que también es el de la
# baja con un clic del cliente de correo (RFC 8058), sin token CSRF.
class UnsubscriptionsController < ApplicationController
  layout "public"

  allow_unauthenticated_access
  skip_forgery_protection only: :create
  before_action :set_preferences

  def show
  end

  def create
    @preferences.update_all(enabled: false, updated_at: Time.current)
    render :done
  end

  private
    def set_preferences
      @token = params[:token]
      @preferences = NotificationPreference.from_unsubscribe_token(@token)
      render :invalid, status: :not_found unless @preferences
    end
end
