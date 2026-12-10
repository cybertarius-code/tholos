require "rails_helper"

# Convertir un deseo en hucha o meta (US-0409)
RSpec.describe "Wishlist conversions", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:wish) { create(:wishlist_item, household: household, name: "Portátil", cost_input: "1.500", priority: "need") }

  before { sign_in_as(user) }

  it "convierte en hucha con un clic y lleva a la hucha" do
    post wishlist_item_conversion_path(wish), params: { tipo: "hucha" }

    goal = Goal.last
    expect(response).to redirect_to(goal_path(goal))
    expect(goal).to have_attributes(kind: "sinking_fund", target_cents: 150_000)
    follow_redirect!
    expect(response.body).to include("Hucha creada desde «Portátil»", "0,00 € de 1.500,00 €")
  end

  it "en la galería, el convertido enseña \"Ahorrando\" con su enlace y ya no ofrece convertir" do
    get wishlist_items_path
    expect(response.body).to include("Convertir en hucha", "Convertir en meta")

    post wishlist_item_conversion_path(wish), params: { tipo: "meta" }
    get wishlist_items_path
    expect(response.body).to include("Ahorrando", goal_path(Goal.last))
    expect(response.body).not_to include("Convertir en hucha")
  end

  it "sin coste, el formulario pide el objetivo y vuelve con el error si falta" do
    free = create(:wishlist_item, household: household, name: "Auriculares")

    get wishlist_items_path
    expect(response.body).to include(new_wishlist_item_conversion_path(free, tipo: "hucha"))
    get new_wishlist_item_conversion_path(free, tipo: "meta")
    expect(response.body).to include("Ahorrar para «Auriculares»")

    post wishlist_item_conversion_path(free), params: { tipo: "meta", target_input: "" }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco")

    post wishlist_item_conversion_path(free), params: { tipo: "meta", target_input: "200" }
    expect(Goal.last).to have_attributes(kind: "savings", target_cents: 20_000)
  end

  it "un deseo ya convertido no se convierte otra vez" do
    wish.convert("hucha")

    post wishlist_item_conversion_path(wish), params: { tipo: "meta" }
    expect(response).to redirect_to(wishlist_items_path)
    expect(flash[:error]).to include("ya se ha convertido")
    expect(Goal.count).to eq(1)
    get new_wishlist_item_conversion_path(wish)
    expect(response).to redirect_to(wishlist_items_path)
  end

  it "un tipo desconocido es una petición incorrecta" do
    post wishlist_item_conversion_path(wish), params: { tipo: "otra" }

    expect(response).to have_http_status(:bad_request)
  end

  it "los deseos de otro hogar no se convierten" do
    foreign = create(:wishlist_item, cost_input: "100")

    post wishlist_item_conversion_path(foreign), params: { tipo: "hucha" }
    expect(response).to have_http_status(:not_found)
    expect(Goal.count).to eq(0)
  end
end
