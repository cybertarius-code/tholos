# Catálogo de valores (US-0501), en /patrimonio/valores
class SecuritiesController < ApplicationController
  before_action :set_security, only: %i[ edit update destroy ]

  def index
    @securities = Current.household.securities.ordered.to_a
  end

  # Ficha del valor (US-0504): precio actual, registro de precios, histórico con
  # su gráfica y las posiciones que lo tienen
  def show
    @security = Current.household.securities.find(params[:id])
    @price = @security.prices.new(date: Date.current)
    @prices = @security.prices.recent_first.to_a.reject(&:new_record?)
    @holdings = @security.holdings.includes(:account).to_a
  end

  def new
    @security = Current.household.securities.new(currency: Current.household.base_currency, kind: "etf")
  end

  def create
    @security = Current.household.securities.new(security_params)

    if @security.save
      redirect_to security_path(@security), success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @security.update(security_params)
      redirect_to security_path(@security), success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    if @security.destroy
      redirect_to securities_path, success: t(".success"), status: :see_other
    else
      redirect_to edit_security_path(@security), error: t(".in_use"), status: :see_other
    end
  end

  private
    def set_security
      @security = Current.household.securities.find(params[:id])
    end

    def security_params
      params.expect(security: %i[ name symbol isin kind sector currency ])
    end
end
