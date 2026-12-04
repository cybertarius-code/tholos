# Genera cada día los movimientos programados de los pagos recurrentes activos
# (US-0203). Corre a las 06:00 (config/recurring.yml); al ser idempotente, puede
# repetirse o solaparse sin duplicar nada. También cierra los periodos de
# prueba vencidos (US-0208).
module RecurringPayments
  class GenerateJob < ApplicationJob
    def perform
      RecurringPayment.active.includes(:household).find_each(&:generate_scheduled!)
      # Después de generar: las ocurrencias de la prueba ya se saltaron (US-0208)
      RecurringPayment.end_trials!
    end
  end
end
