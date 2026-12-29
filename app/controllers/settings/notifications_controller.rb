module Settings
  # Qué avisos por email recibe el usuario de este hogar (US-0608)
  class NotificationsController < ApplicationController
    before_action :set_preferences

    def show
    end

    def update
      @preferences.each { |preference| preference.assign_attributes(preference_params(preference)) }

      if @preferences.all?(&:valid?)
        NotificationPreference.transaction { @preferences.each(&:save!) }
        redirect_to settings_notifications_path, success: t(".success")
      else
        render :show, status: :unprocessable_content
      end
    end

    private
      def set_preferences
        @preferences = NotificationPreference.for(Current.user, Current.household)
      end

      def preference_params(preference)
        attributes = preference.upcoming_payment? ? %i[ enabled days_before ] : %i[ enabled ]
        params.dig(:preferences, preference.kind)&.permit(*attributes) || {}
      end
  end
end
