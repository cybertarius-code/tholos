module Transactions
  # Registrar pago (US-0204): confirma un movimiento programado cuando llega al
  # banco, con el importe y la fecha reales. Se abre en el modal; al guardar
  # refresca la página de debajo (lista y saldos) sin recargarla.
  class PaymentsController < ApplicationController
    layout :modal_layout

    before_action :set_transaction

    def new
      # Ya conciliado (otra pestaña, doble clic): no se ofrece
      raise ActiveRecord::RecordNotFound unless @transaction.scheduled?

      @transaction.date = [ @transaction.date, Date.current ].min
    end

    def create
      if @transaction.record_payment(**params.expect(transaction: %i[ amount_input date ]).to_h.symbolize_keys)
        return close_modal_and_refresh(t(".success")) if modal_request?

        redirect_to account_path(@transaction.account_id), success: t(".success")
      else
        render :new, status: :unprocessable_content
      end
    end

    private
      def set_transaction
        @transaction = Current.household.transactions.find(params[:transaction_id])
      end
  end
end
