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

  it "al decidir una fila crea la regla en el modal y se aplica al resto sin perder lo que está a medias (US-0605)" do
    concept = "COMPRA TARJ. 1234XXXXXXXX5678 FARMACIA SOL"
    import = stage_statement(account, [ [ "10/02/2026", concept, "-5.00" ], [ "11/02/2026", concept, "-6.00" ], [ "12/02/2026", "OTRA COSA", "-7.00" ] ])
    first, second, third = import_rows(import)
    visit account_import_path(account, import)

    within("#import_row_#{third.id}") { fill_in "Concepto", with: "A medias" }
    within("#import_row_#{first.id}") do
      select "Salud", from: "Es…"
      click_button "Guardar"
      click_link "Crear regla: contiene «FARMACIA SOL» → Salud"
    end
    within("dialog") do
      expect(page).to have_field("Texto", with: "FARMACIA SOL")
      fill_in "Beneficiario", with: "Farmacia Sol"
      click_button "Guardar regla"
    end

    expect(page).to have_content("Se ha aplicado a 1 fila más de este extracto.")
    expect(page).to have_no_css("dialog")
    within("#import_row_#{second.id}") do
      expect(page).to have_select("Es…", selected: "Salud")
      expect(page).to have_content("Se guardará como «Farmacia Sol»")
    end
    within("#import_row_#{third.id}") { expect(page).to have_field("Concepto", with: "A medias") }
    expect(page).to have_content("1 fila propuesta · 1 sin decidir")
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
