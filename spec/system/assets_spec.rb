require "rails_helper"

RSpec.describe "Assets", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "assets@example.com", password: password) }

  it "da de alta un bien con su préstamo desde Patrimonio (US-0505)" do
    household = Household.joins(:memberships).find_by!(memberships: { user_id: user.id })
    create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    within("aside") { click_link I18n.t("navigation.net_worth") }
    click_link I18n.t("holdings.tabs.assets")
    click_link I18n.t("assets.index.new"), match: :first
    fill_in "Nombre", with: "Coche"
    select "Vehículo", from: "Categoría"
    fill_in "Precio de compra", with: "12000"
    select "Préstamo coche (EUR)", from: "Préstamo que lo financia"
    click_button I18n.t("assets.form.submit")

    expect(page).to have_content(I18n.t("assets.create.success"))
    expect(page).to have_css("[data-figure='net']", text: "4.000,00 €")

    # Valoraciones (US-0506): el valor actual y el neto cambian
    fill_in "Valor", with: "10500"
    click_button I18n.t("assets.valuations.submit")
    expect(page).to have_css("[data-figure='value']", text: "10.500,00 €")
    expect(page).to have_css("[data-figure='net']", text: "2.500,00 €")
  end
end
