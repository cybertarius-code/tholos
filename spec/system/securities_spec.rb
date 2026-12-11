require "rails_helper"

RSpec.describe "Securities", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "securities@example.com", password: password) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "da de alta un valor desde Patrimonio (US-0501)" do
    sign_in
    within("aside") { click_link I18n.t("navigation.net_worth") }
    click_link I18n.t("securities.index.title")
    click_link I18n.t("securities.index.new"), match: :first

    fill_in "Nombre", with: "Vanguard FTSE All-World"
    fill_in "Símbolo", with: "vwce"
    fill_in "ISIN", with: "IE00BK5BQT80"
    select "ETF", from: "Tipo"
    click_button I18n.t("securities.form.submit")

    expect(page).to have_content(I18n.t("securities.create.success"))
    expect(page).to have_content("VWCE · IE00BK5BQT80")
    expect(page).to have_content("EUR")
  end
end
