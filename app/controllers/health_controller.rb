# /up: Rails ha arrancado y la base de datos responde (US-0708). La consultan
# bin/deploy y la vigilancia externa, sin sesión.
class HealthController < Rails::HealthController
  def show
    ActiveRecord::Base.with_connection { |connection| connection.select_value("SELECT 1") }
    super
  end

  private
    def render_down
      respond_to do |format|
        format.html { render html: html_status(color: "red"), status: :service_unavailable }
        format.json { render json: { status: "down", timestamp: Time.current.iso8601 }, status: :service_unavailable }
      end
    end
end
