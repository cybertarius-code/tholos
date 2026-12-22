# Bienes (US-0505), en /patrimonio/bienes: galería con valor actual y neto,
# ficha, alta, edición y borrado
class AssetsController < ApplicationController
  before_action :set_asset, only: %i[ edit update destroy ]

  def index
    @summaries = Asset::Summary.for(Current.household.assets.includes(:loan_account).ordered.to_a)
  end

  def show
    @asset = Current.household.assets.includes(:loan_account).find(params[:id])
    @summary = Asset::Summary.for([ @asset ]).first
    # Histórico de valor y el formulario de una valoración nueva (US-0506)
    @valuations = @asset.valuations.recent_first.to_a
    @valuation = Valuation.new(date: Date.current)
  end

  def new
    @asset = Current.household.assets.new(currency: Current.household.base_currency)
  end

  def create
    @asset = Current.household.assets.new(asset_params)

    if @asset.save
      redirect_to net_worth_asset_path(@asset), success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @asset.update(asset_params)
      redirect_to net_worth_asset_path(@asset), success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @asset.destroy!
    redirect_to net_worth_assets_path, success: t(".success"), status: :see_other
  end

  private
    def set_asset
      @asset = Current.household.assets.find(params[:id])
    end

    def asset_params
      params.expect(asset: %i[ name category usage purchased_on purchase_price_input currency loan_account_id
                               include_in_net_worth notes ])
    end
end
