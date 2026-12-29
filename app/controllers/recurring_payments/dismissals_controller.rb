module RecurringPayments
  # Descarta un candidato a recurrente (US-0609)
  class DismissalsController < ApplicationController
    def create
      attributes = params.expect(dismissal: %i[ payee_key amount_cents ])
      dismissal = RecurringCandidateDismissal.new(household: Current.household, **attributes)
      return head :unprocessable_content if dismissal.invalid?

      # Pulsado dos veces: ya estaba descartado
      RecurringCandidateDismissal.insert_all([ dismissal.attributes.slice("household_id", "payee_key", "amount_cents") ])
      redirect_to recurring_payments_path, success: t(".success")
    end
  end
end
