# Genera cada día los movimientos programados de los pagos recurrentes activos
# (US-0203). Corre a las 06:00 (config/recurring.yml); al ser idempotente, puede
# repetirse o solaparse sin duplicar nada.
module RecurringPayments
  class GenerateJob < ApplicationJob
    def perform
      RecurringPayment.active.includes(:household).find_each(&:generate_scheduled!)
    end
  end
end
