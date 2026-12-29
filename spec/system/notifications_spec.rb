require "rails_helper"

RSpec.describe "Avisos por email", type: :system do
  let(:user) { create(:user, :with_household) }

  # La emulación sobrevive a la navegación: sin limpiarla afecta a otros specs
  after { page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride") }

  it "se activan desde Ajustes y caben en un móvil" do
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password1234"
    find("form [type=submit]").click
    expect(page).to have_current_path(dashboard_path)

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit settings_path
    click_link "Avisos por email"
    check "Próximos vencimientos"
    fill_in "Días de antelación", with: "5"
    click_button "Guardar"

    expect(page).to have_text("Avisos guardados.")
    expect(page).to have_checked_field("Próximos vencimientos")
    expect(page).to have_unchecked_field("Metas retrasadas")
    expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true)
    page.save_screenshot("/tmp/it17-avisos.png") if ENV["SHOTS"]
  end
end
