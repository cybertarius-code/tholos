module WishlistItems
  # Imagen de un deseo (US-0408), servida por la app y acotada al hogar, como
  # los recibos: las rutas de Active Storage están desactivadas.
  class ImagesController < ApplicationController
    before_action :set_item

    def show
      image = @item.image
      raise ActiveRecord::RecordNotFound unless image.attached?

      # La miniatura puede cambiar de formato (HEIC → PNG): tipo y nombre, los suyos
      blob = params[:size] == "thumb" ? image.variant(:thumb).processed.image.blob : image.blob
      response.headers["Cache-Control"] = "private, max-age=300"
      send_data blob.download, filename: blob.filename.to_s, type: blob.content_type, disposition: :inline
    end

    def destroy
      @item.image.purge_later if @item.image.attached?
      redirect_to edit_wishlist_item_path(@item), success: t(".success"), status: :see_other
    end

    private
      def set_item
        @item = Current.household.wishlist_items.with_attached_image.find(params[:wishlist_item_id])
      end
  end
end
