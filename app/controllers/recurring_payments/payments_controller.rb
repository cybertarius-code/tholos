module RecurringPayments
  # "Generar y registrar" (US-0202): registra desde la tarjeta de vencimientos la
  # próxima ocurrencia de un pago que aún no tiene movimiento programado (cae
  # más allá de la antelación del hogar). Mismo modal que Transactions::PaymentsController.
  class PaymentsController < ApplicationController
    layout :modal_layout

    before_action :set_recurring_payment

    def new
      raise ActiveRecord::RecordNotFound unless @recurring_payment.next_occurrence_pending?

      @transaction = Transaction.new(amount_input: @recurring_payment.amount_input,
                                     date: [ @recurring_payment.next_due_on, Date.current ].min)
    end

    def create
      @transaction = @recurring_payment.record_next_payment(**params.expect(transaction: %i[ amount_input date ]).to_h.symbolize_keys)

      if @transaction.errors.none?
        return close_modal_and_refresh(t("transactions.payments.create.success")) if modal_request?

        redirect_to dashboard_path, success: t("transactions.payments.create.success")
      else
        render :new, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      # El job la generó entretanto: se registra desde su movimiento programado
      return close_modal_and_refresh(t(".already_generated"), variant: :error) if modal_request?

      redirect_to dashboard_path, error: t(".already_generated")
    end

    private
      def set_recurring_payment
        @recurring_payment = Current.household.recurring_payments.find(params[:recurring_payment_id])
      end
  end
end
