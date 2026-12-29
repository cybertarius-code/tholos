# El resumen semanal (US-0614), los lunes a las 08:00 de Madrid (config/recurring.yml)
module Alerts
  class WeeklyJob < ApplicationJob
    def perform
      NotificationPreference.enabled.weekly.find_each { |preference| DeliverSummaryJob.perform_later(preference) }
    end
  end
end
