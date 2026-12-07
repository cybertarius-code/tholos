module RecurringPayments
  # Pausar, reanudar y cancelar un pago recurrente (US-0207). Si al pausar o
  # cancelar quedan movimientos programados sin registrar, antes se pregunta
  # si se borran o se dejan (edit).
  class StatusesController < ApplicationController
    SCHEDULED_CHOICES = %w[ delete keep ].freeze

    before_action :set_recurring_payment
    before_action :set_status

    # La pregunta: ¿qué hago con los programados pendientes?
    def edit
      @pending = @recurring_payment.pending_scheduled.order(:date).to_a
      redirect_to recurring_payments_path(estado: @recurring_payment.status) if @status == "active" || @pending.empty?
    end

    def update
      if @status == "active"
        @recurring_payment.resume!
      else
        choice = params[:scheduled].presence_in(SCHEDULED_CHOICES)
        if choice.nil? && @recurring_payment.pending_scheduled.exists?
          return redirect_to edit_recurring_payment_status_path(@recurring_payment, status: @status)
        end

        @recurring_payment.stop!(@status, drop_scheduled: choice == "delete")
      end

      redirect_to recurring_payments_path(estado: @status), success: t(".#{@status}", name: @recurring_payment.name)
    rescue ActiveRecord::RecordInvalid => error
      redirect_to recurring_payments_path(estado: @recurring_payment.status_in_database),
                  error: error.record.errors.full_messages.to_sentence
    end

    private
      def set_recurring_payment
        @recurring_payment = Current.household.recurring_payments.find(params[:recurring_payment_id])
      end

      def set_status
        @status = params[:status].presence_in(RecurringPayment::STATUSES)
        raise ActionController::BadRequest, "Estado no válido" if @status.nil? || @status == @recurring_payment.status
      end
  end
end
