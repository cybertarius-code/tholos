# Lista de deseos (US-0408): galería con filtros por prioridad y estado
# (?prioridad=, ?estado=; por defecto, los deseados), alta, edición y borrado
class WishlistItemsController < ApplicationController
  ALL = "todos".freeze

  before_action :set_item, only: %i[ edit update destroy ]

  def index
    @status = params[:estado].presence_in([ *WishlistItem::STATUSES, ALL ]) || "wished"
    @priority = params[:prioridad].presence_in(WishlistItem::PRIORITIES)
    scope = Current.household.wishlist_items
    @any = @status != "wished" || @priority || scope.exists?
    scope = scope.where(status: @status) unless @status == ALL
    scope = scope.where(priority: @priority) if @priority
    @items = scope.ordered.with_attached_image.includes(:category, :goal).to_a
  end

  def new
    @item = Current.household.wishlist_items.new(currency: Current.household.base_currency)
  end

  def create
    @item = Current.household.wishlist_items.new(item_params)

    if @item.save
      redirect_to wishlist_items_path, success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @item.update(item_params)
      redirect_to wishlist_items_path(estado: (@item.status unless @item.wished?)), success: t(".success")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @item.destroy!
    redirect_to wishlist_items_path, success: t(".success")
  end

  private
    def set_item
      @item = Current.household.wishlist_items.with_attached_image.find(params[:id])
    end

    def item_params
      params.expect(wishlist_item: %i[ name cost_input currency priority category_id store url status image notes ])
    end
end
