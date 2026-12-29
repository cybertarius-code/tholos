# El correo diario de avisos (US-0608), a la 01:00 de Madrid (config/recurring.yml):
# un job por usuario con algún aviso activado, para que un fallo no afecte al resto.
module Alerts
  class DailyJob < ApplicationJob
    def perform
      users = NotificationPreference.enabled.daily.distinct.pluck(:user_id)
      User.where(id: users).find_each { |user| DeliverJob.perform_later(user) }
    end
  end
end
