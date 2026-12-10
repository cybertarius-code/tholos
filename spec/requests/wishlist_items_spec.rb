require "rails_helper"

# Lista de deseos (US-0408)
RSpec.describe "Wishlist items", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  def wish(name, **attributes)
    create(:wishlist_item, household: household, name: name, **attributes)
  end

  it "sin deseos, un estado vacío que ofrece crear el primero" do
    get wishlist_items_path

    expect(response.body).to include(I18n.t("wishlist_items.index.empty_title"), new_wishlist_item_path)
  end

  it "crea un deseo con coste, prioridad, tienda, URL e imagen" do
    category = create(:category, household: household, name: "Tecnología")
    post wishlist_items_path, params: { wishlist_item: {
      name: "Portátil", cost_input: "1.500", currency: "EUR", priority: "want", category_id: category.id,
      store: "PcComponentes", url: "https://www.example.com/portatil", image: fixture_file_upload("recibo.jpg")
    } }

    expect(response).to redirect_to(wishlist_items_path)
    item = WishlistItem.last
    expect(item).to have_attributes(name: "Portátil", cost_cents: 150_000, priority: "want", store: "PcComponentes", category_id: category.id)
    expect(item.image).to be_attached

    follow_redirect!
    expect(response.body).to include("Portátil", "1.500,00 €", "PcComponentes", wishlist_item_image_path(item, size: "thumb"))
    link = Nokogiri::HTML(response.body).at_css("a[href='https://www.example.com/portatil']")
    expect(link.to_h).to include("target" => "_blank", "rel" => "noopener noreferrer")
  end

  it "un deseo no válido vuelve al formulario con los errores" do
    post wishlist_items_path, params: { wishlist_item: { name: "", url: "javascript:alert(1)", image: fixture_file_upload("factura.pdf") } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco", "debe empezar por http:// o https://", "debe ser una imagen")
  end

  it "filtra por estado (por defecto, los deseados) y por prioridad" do
    wish("Portátil", priority: "need")
    wish("Altavoz", priority: "nice")
    wish("Bici", status: "purchased")
    wish("Patinete", status: "discarded")

    get wishlist_items_path
    expect(names).to eq(%w[ Portátil Altavoz ])
    get wishlist_items_path(prioridad: "nice")
    expect(names).to eq(%w[ Altavoz ])
    get wishlist_items_path(estado: "purchased")
    expect(names).to eq(%w[ Bici ])
    get wishlist_items_path(estado: "todos")
    expect(names).to contain_exactly("Portátil", "Altavoz", "Bici", "Patinete")
    get wishlist_items_path(estado: "discarded", prioridad: "need")
    expect(response.body).to include(I18n.t("wishlist_items.index.filtered_empty"))
  end

  it "edita el estado y lleva a la galería de ese estado" do
    item = wish("Portátil")

    patch wishlist_item_path(item), params: { wishlist_item: { status: "purchased" } }
    expect(response).to redirect_to(wishlist_items_path(estado: "purchased"))
    expect(item.reload).to be_purchased
  end

  it "sirve la imagen acotada al hogar, la miniatura y la quita" do
    item = wish("Portátil", image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg")))

    get wishlist_item_image_path(item)
    expect(response.media_type).to eq("image/jpeg")
    get wishlist_item_image_path(item, size: "thumb")
    expect(response).to have_http_status(:ok)

    delete wishlist_item_image_path(item)
    expect(response).to redirect_to(edit_wishlist_item_path(item))
    perform_enqueued_jobs
    expect(item.reload.image).not_to be_attached
  end

  it "borra un deseo" do
    item = wish("Portátil")

    expect { delete wishlist_item_path(item) }.to change(WishlistItem, :count).by(-1)
  end

  it "los deseos de otro hogar no existen" do
    other = create(:wishlist_item, image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg")))

    get edit_wishlist_item_path(other)
    expect(response).to have_http_status(:not_found)
    get wishlist_item_image_path(other)
    expect(response).to have_http_status(:not_found)
    patch wishlist_item_path(other), params: { wishlist_item: { name: "x" } }
    expect(response).to have_http_status(:not_found)
  end

  it "la galería no hace N+1 con imágenes y categorías" do
    category = create(:category, household: household, name: "Tecnología")
    wish("Uno", category: category, image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg")))
    get wishlist_items_path
    few = count_queries { get wishlist_items_path }

    4.times { |i| wish("Más #{i}", category: category, image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg"))) }
    expect(count_queries { get wishlist_items_path }).to eq(few)
  end

  def names
    Nokogiri::HTML(response.body).css("li[id^='wishlist_item_'] a[href$='/editar']").map(&:text)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
