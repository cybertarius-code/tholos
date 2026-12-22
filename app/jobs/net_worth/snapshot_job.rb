# Guarda el día 1 de cada mes el patrimonio del cierre del mes anterior de cada
# hogar (US-0508), a las 02:00 de Madrid (config/recurring.yml). Idempotente: si
# ya hay un snapshot de esa fecha, no lo toca.
module NetWorth
  class SnapshotJob < ApplicationJob
    def perform
      closing = Date.current.beginning_of_month - 1
      Household.find_each { |household| NetWorthSnapshot.capture!(household, on: closing, source: "auto") }
    end
  end
end
