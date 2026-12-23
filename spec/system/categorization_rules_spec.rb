require "rails_helper"

# Reglas de categorización (US-0604)
RSpec.describe "Categorization rules", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "reglas@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:account) { create(:account, household: household, name: "Corriente") }

  before do
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "crea una regla desde Ajustes, la prueba y la aplica al importar" do
    create(:transaction, account: account, payee: "MERCADONA SOL", date: 2.days.ago.to_date)
    visit settings_path
    click_link "Reglas de importación"
    click_link "Nueva regla"
    fill_in "Texto", with: "Mercadona"
    select "Alimentación", from: "Proponer"
    fill_in "Beneficiario", with: "Mercadona"
    click_button "Guardar regla"
    expect(page).to have_content("Contiene «Mercadona» → Alimentación")

    click_link "Probar"
    expect(page).to have_content("Encaja 1 movimiento.")

    import = stage_statement(account, [ [ "10/02/2026", "COMPRA MERCADONA", "-20.00" ] ])
    visit account_import_path(account, import)
    expect(page).to have_select("Es…", selected: "Alimentación")
    expect(page).to have_content("Regla: Mercadona")
  end

  it "la lista, el formulario y la prueba caben en 390 px" do
    rule = create(:categorization_rule, household: household, pattern: "COMPRA TARJ. SUPERMERCADOS DEL BARRIO", payee: "Supermercados del barrio")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 2, mobile: true)

    [ settings_path, categorization_rules_path, edit_categorization_rule_path(rule), categorization_rule_trial_path(rule) ].each do |path|
      visit path
      expect(page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")).to be(true), path
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
