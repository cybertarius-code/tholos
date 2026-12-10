require "rails_helper"

# Lista de deseos (US-0408)
RSpec.describe "Wishlist", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "wishlist@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "crea un deseo con imagen desde la barra lateral, lo filtra y lo marca comprado" do
    sign_in
    within("aside") { click_link I18n.t("navigation.wishlist") }
    expect(page).to have_content(I18n.t("wishlist_items.index.empty_title"))
    click_link I18n.t("wishlist_items.index.new"), match: :first

    fill_in "Nombre", with: "Portátil"
    fill_in "Coste", with: "1.500"
    choose "Necesito", allow_label_click: true
    select "Ocio", from: "Categoría"
    fill_in "Tienda", with: "PcComponentes"
    fill_in "Enlace", with: "https://www.example.com/portatil"
    attach_file "Imagen", file_fixture("recibo.jpg")
    click_button I18n.t("wishlist_items.form.submit")

    expect(page).to have_content(I18n.t("wishlist_items.create.success"))
    item = WishlistItem.last
    within("#wishlist_item_#{item.id}") do
      expect(page).to have_content("Portátil")
      expect(page).to have_content("1.500,00 €")
      expect(page).to have_content("PcComponentes · Ocio")
      expect(page).to have_css("img[src='#{wishlist_item_image_path(item, size: 'thumb')}']")
    end

    click_link "Quiero"
    expect(page).to have_content(I18n.t("wishlist_items.index.filtered_empty"))
    click_link "Necesito"
    within("#wishlist_item_#{item.id}") { click_link "Portátil" }
    select "Comprado", from: "Estado"
    click_button I18n.t("wishlist_items.form.submit")

    expect(page).to have_current_path(wishlist_items_path(estado: "purchased"))
    expect(page).to have_css("a[aria-current='page']", text: "Comprados")
    expect(page).to have_css("#wishlist_item_#{item.id}[data-status='purchased']", text: "Comprado")
  end

  it "convierte un deseo en hucha y desde la hucha se vuelve a ver enlazado (US-0409)" do
    wish = household.wishlist_items.create!(name: "Portátil", cost_input: "1.500", priority: "need")
    free = household.wishlist_items.create!(name: "Auriculares")
    sign_in
    visit wishlist_items_path

    within("#wishlist_item_#{wish.id}") { click_button "Convertir en hucha" }
    expect(page).to have_content("Hucha creada desde «Portátil»")
    expect(page).to have_css("[data-figure='percent']", text: "0 %")
    expect(page).to have_content("Hucha · prioridad alta")

    visit wishlist_items_path
    within("#wishlist_item_#{wish.id}") do
      expect(page).to have_content("Ahorrando")
      expect(page).to have_no_button("Convertir en hucha")
    end

    within("#wishlist_item_#{free.id}") { click_link "Convertir en meta" }
    expect(page).to have_checked_field("Meta de ahorro", visible: :all)
    fill_in "Objetivo", with: "200"
    click_button "Crear"
    expect(page).to have_content("Meta creada desde «Auriculares»")
    expect(page).to have_content("0,00 € de 200,00 €")
  end
end
