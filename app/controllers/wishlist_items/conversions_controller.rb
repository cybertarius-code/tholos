module WishlistItems
  # Convertir un deseo en hucha o meta de ahorro (US-0409). Con coste, un clic
  # desde la galería; sin coste, un formulario pide el objetivo.
  class ConversionsController < ApplicationController
    before_action :set_item

    def new
      return redirect_to(wishlist_items_path) unless @item.convertible?

      @to = params[:tipo].presence_in(WishlistItem::CONVERSIONS.keys) || "hucha"
      @goal = Goal.new(target_input: @item.cost_input.to_s)
    end

    def create
      @to = params[:tipo].presence_in(WishlistItem::CONVERSIONS.keys) || raise(ActionController::BadRequest)
      @goal = @item.convert(@to, target_input: params[:target_input])

      if @goal.persisted?
        redirect_to goal_path(@goal), success: t(".success.#{@to}", name: @item.name)
      elsif @goal.errors.of_kind?(:base, :already_converted)
        redirect_to wishlist_items_path, error: @goal.errors.full_messages_for(:base).to_sentence
      else
        render :new, status: :unprocessable_content
      end
    end

    private
      def set_item
        @item = Current.household.wishlist_items.find(params[:wishlist_item_id])
      end
  end
end
