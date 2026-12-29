class RecurringPaymentsController < ApplicationController
  # Vencimientos que enseña la ficha del pago, para saltarlos (US-0205)
  EDIT_UPCOMING_DAYS = 60

  before_action :set_recurring_payment, only: %i[ edit update destroy ]

  # Pestañas Activos / Pausados / Cancelados (US-0207), por próximo vencimiento
  def index
    @status = params[:estado].presence_in(RecurringPayment::STATUSES) || "active"
    @counts = Current.household.recurring_payments.group(:status).count
    @recurring_payments = Current.household.recurring_payments.where(status: @status)
      .includes(:account, :to_account, :category).by_next_due
    # Cargos que se repiten y no están dados de alta (US-0609)
    @candidates = @status == "active" ? RecurringPayments::Candidates.new(Current.household).all : []
  end

  def new
    @recurring_payment = Current.household.recurring_payments.new(
      flow: params[:flow].presence_in(RecurringPayment::FLOWS) || "expense",
      frequency: "monthly", starts_on: Date.current
    )
    # Relleno desde un candidato (US-0609)
    @recurring_payment.assign_attributes(recurring_payment_params) if params.key?(:recurring_payment)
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
    load_upcoming
  end

  def update
    if @recurring_payment.update(recurring_payment_params)
      @recurring_payment.generate_scheduled!
      redirect_to recurring_payments_path, success: t(".success")
    else
      load_upcoming
      render :edit, status: :unprocessable_content
    end
  end

  # Solo sin movimientos: con movimientos se cancela, para conservar el histórico (US-0207)
  def destroy
    if @recurring_payment.destroy
      redirect_to recurring_payments_path(estado: @recurring_payment.status), success: t(".success")
    else
      redirect_to edit_recurring_payment_path(@recurring_payment), error: @recurring_payment.errors.full_messages.to_sentence
    end
  end

  private
    def load_upcoming
      @upcoming = RecurringPayments::Upcoming.new(Current.household, to: Date.current + EDIT_UPCOMING_DAYS,
                                                  recurring_payment: @recurring_payment)
    end

    def set_recurring_payment
      @recurring_payment = Current.household.recurring_payments.find(params[:id])
    end

    def recurring_payment_params
      params.expect(recurring_payment: %i[ name flow kind amount_input account_id to_account_id category_id
                                           frequency starts_on ends_on priority trial_ends_on notes ])
    end
end
