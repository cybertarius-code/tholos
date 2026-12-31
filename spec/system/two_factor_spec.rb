require "rails_helper"

# El recorrido entero en el navegador (US-0709), con el secreto que vería quien no puede escanear el QR
RSpec.describe "Verificación en dos pasos", type: :system do
  let(:user) { create(:user, :with_household) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password1234"
    click_button I18n.t("sessions.new.submit")
  end

  it "se activa, se entra con un código de recuperación y se desactiva" do
    sign_in
    expect(page).to have_current_path(dashboard_path)
    visit settings_sessions_path
    click_link I18n.t("settings.two_factors.set_up")
    expect(page).to have_css("[role=img] svg")
    totp = ROTP::TOTP.new(find("#otp_secret").text.delete(" "))
    fill_in "otp_code", with: totp.now
    click_button I18n.t("settings.two_factors.show.enable")

    expect(page).to have_css("#recovery_codes li", count: 10)
    codes = all("#recovery_codes li").map(&:text)
    click_link I18n.t("settings.two_factors.recovery_codes.done")
    expect(page).to have_content(I18n.t("settings.two_factors.status_on"))

    page.driver.browser.manage.delete_all_cookies
    sign_in
    expect(page).to have_current_path(session_second_factor_path)
    fill_in "otp_code", with: "000000"
    click_button I18n.t("sessions.second_factors.show.submit")
    expect(page).to have_content(I18n.t("sessions.second_factors.create.invalid"))
    fill_in "otp_code", with: codes.first
    click_button I18n.t("sessions.second_factors.show.submit")
    expect(page).to have_current_path(dashboard_path)

    visit settings_two_factor_path
    expect(page).to have_content("Te quedan 9 códigos")
    fill_in "password", with: "password1234"
    fill_in "otp_code", with: codes.second
    click_button I18n.t("settings.two_factors.show.disable")
    expect(page).to have_content(I18n.t("settings.two_factors.destroy.success"))
    expect(page).to have_content(I18n.t("settings.two_factors.status_off"))
  end
end
