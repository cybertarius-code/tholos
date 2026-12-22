# Operaciones de compra y venta (US-0502), en /patrimonio/operaciones. La
# posición se busca o se crea al registrar la primera operación de un valor
# en una cuenta; cada operación mueve el efectivo de la cuenta (ADR-0020).
class TradesController < ApplicationController
  before_action :set_trade, only: %i[ edit update destroy ]

  def new
    @trade = Trade.new(household: Current.household, date: Date.current, kind: params[:kind].presence_in(Trade::KINDS) || "buy",
                       account_id: params[:account_id], security_id: params[:security_id])
    load_choices
  end

  def create
    @trade = Trade.new(create_params.merge(household: Current.household))

    if @trade.save
      redirect_to holding_path(@trade.holding_id), success: t(".success.#{@trade.kind}")
    else
      load_choices
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @trade.update(update_params)
      redirect_to holding_path(@trade.holding_id), success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @trade.destroy
      holding_gone = !Holding.exists?(@trade.holding_id)
      redirect_to holding_gone ? account_path(@trade.holding.account_id) : holding_path(@trade.holding_id),
        success: t(".success"), status: :see_other
    else
      redirect_to edit_trade_path(@trade), error: @trade.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private
    def set_trade
      @trade = Trade.joins(:holding).where(holdings: { household_id: Current.household.id })
        .includes(holding: %i[ account security ]).find(params[:id])
    end

    # Cuentas desde las que se opera (abiertas) y valores del catálogo
    def load_choices
      @accounts = Current.household.accounts.open.where(kind: Holding::ACCOUNT_KINDS).ordered.to_a
      @securities = Current.household.securities.ordered.to_a
    end

    def create_params
      params.expect(trade: %i[ account_id security_id kind date quantity_input amount_input fee_input notes ])
    end

    def update_params
      params.expect(trade: %i[ kind date quantity_input amount_input fee_input notes ])
    end
end
