class RecurringPaymentsController < ApplicationController
  before_action :set_recurring_payment, only: %i[ edit update ]

  # Lista provisional por próximo vencimiento; las pestañas llegan con US-0207
  def index
    @recurring_payments = Current.household.recurring_payments
      .includes(:account, :to_account, :category).by_next_due
  end

  def new
    @recurring_payment = Current.household.recurring_payments.new(
      flow: params[:flow].presence_in(RecurringPayment::FLOWS) || "expense",
      frequency: "monthly", starts_on: Date.current
    )
  end

  def create
    @recurring_payment = Current.household.recurring_payments.new(recurring_payment_params)

    if @recurring_payment.save
      @recurring_payment.generate_scheduled!
      redirect_to recurring_payments_path, success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @recurring_payment.update(recurring_payment_params)
      @recurring_payment.generate_scheduled!
      redirect_to recurring_payments_path, success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  private
    def set_recurring_payment
      @recurring_payment = Current.household.recurring_payments.find(params[:id])
    end

    def recurring_payment_params
      params.expect(recurring_payment: %i[ name flow kind amount_input account_id to_account_id category_id
                                           frequency starts_on ends_on priority notes ])
    end
end
