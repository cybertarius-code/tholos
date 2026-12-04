require "rails_helper"

RSpec.describe "Mobile layout", type: :system do
  let(:password) { "password1234" }
  let(:user) { create(:user, :with_household, password: password) }

  def emulate_viewport(width)
    # headless Chrome enforce un ancho mínimo de ventana de 500 px;
    # la emulación CDP sí permite un viewport real de 390 px.
    page.driver.browser.execute_cdp(
      "Emulation.setDeviceMetricsOverride",
      width: width, height: 844, deviceScaleFactor: 2, mobile: true
    )
  end

  before { emulate_viewport(390) }

  after do
    # La emulación sobrevive a la navegación: hay que limpiarla
    # para no afectar a otros system specs del mismo navegador.
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  rescue Selenium::WebDriver::Error::WebDriverError
    nil
  end

  def expect_no_horizontal_scroll
    scroll_width, inner_width = page.evaluate_script(
      "document.documentElement.scrollWidth + ',' + window.innerWidth"
    ).split(",").map(&:to_i)
    expect(scroll_width).to be <= inner_width
  end

  it "recorre landing, login, dashboard y logout sin scroll horizontal" do
    visit root_path
    expect(page).to have_current_path(root_path)
    expect(page.evaluate_script("window.innerWidth")).to eq(390)
    expect_no_horizontal_scroll

    visit new_session_path
    expect_no_horizontal_scroll

    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
    expect(page).to have_content(I18n.t("recurring_payments.upcoming.title"))
    expect_no_horizontal_scroll

    find("nav summary", text: I18n.t("navigation.more")).click
    find("details").click_button(I18n.t("shared.sign_out"))
    expect(page).to have_current_path(new_session_path)
    expect_no_horizontal_scroll
  end

  it "abre Recurrentes desde Más y el formulario cabe sin scroll horizontal (US-0201)" do
    account = create(:account, household: Household.joins(:memberships).find_by!(memberships: { user_id: user.id }), name: "Corriente Sabadell")
    create(:recurring_payment, :transfer, household: account.household, account: account, name: "Ahorro mensual")
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    find("nav summary", text: I18n.t("navigation.more")).click
    find("details").click_link(I18n.t("navigation.recurring_payments"))
    expect(page).to have_content("Ahorro mensual")
    expect_no_horizontal_scroll
    page.save_screenshot(Rails.root.join("tmp/capybara/recurring_index_390.png").to_s) if ENV["SCREENSHOTS"]

    click_link I18n.t("recurring_payments.index.new")
    expect(page).to have_field("Nombre")
    expect_no_horizontal_scroll
    page.save_screenshot(Rails.root.join("tmp/capybara/recurring_form_390.png").to_s) if ENV["SCREENSHOTS"]
  end

  it "registra un pago programado desde la lista sin scroll horizontal (US-0204)" do
    household = Household.joins(:memberships).find_by!(memberships: { user_id: user.id })
    visa = create(:account, :credit_card, household: household, name: "Visa")
    create(:transaction, :scheduled, account: visa, payee: "Netflix", amount_cents: -1_399, date: Date.current)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    visit transactions_path
    click_link I18n.t("transactions.payments.new.title")
    expect(page).to have_field("Importe", with: "13,99")
    expect_no_horizontal_scroll
    page.save_screenshot(Rails.root.join("tmp/capybara/record_payment_390.png").to_s) if ENV["SCREENSHOTS"]

    click_button I18n.t("transactions.payments.new.submit")
    expect(page).to have_content(I18n.t("transactions.payments.create.success"))
    expect(page).to have_no_link(I18n.t("transactions.payments.new.title"))
    expect_no_horizontal_scroll
  end

  it "abre el resumen de coste desde Recurrentes y cabe sin scroll horizontal (US-0206)" do
    household = Household.joins(:memberships).find_by!(memberships: { user_id: user.id })
    account = create(:account, household: household, name: "Corriente Sabadell")
    household.recurring_payments.create!(name: "Gimnasio", flow: "expense", account_id: account.id, amount_input: "10",
                                         frequency: "weekly", starts_on: Date.current + 3, priority: "cancel_soon")
    household.recurring_payments.create!(name: "Netflix", flow: "expense", account_id: account.id, amount_input: "13,99",
                                         frequency: "monthly", starts_on: Date.current + 5, priority: "replaceable")
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    visit recurring_payments_path
    click_link I18n.t("recurring_payments.index.summary")
    expect(page).to have_content("57,32 €")
    expect(page).to have_content(I18n.t("recurring_payments.summaries.show.to_review"))
    expect_no_horizontal_scroll
    page.save_screenshot(Rails.root.join("tmp/capybara/recurring_summary_390.png").to_s) if ENV["SCREENSHOTS"]
  end

  [ 390, 360 ].each do |width|
    it "las etiquetas de la barra inferior caben en su columna a #{width} px (IX-0010)" do
      emulate_viewport(width)
      visit new_session_path
      fill_in "email_address", with: user.email_address
      fill_in "password", with: password
      click_button I18n.t("sessions.new.submit")
      expect(page).to have_current_path(dashboard_path)
      expect(page.evaluate_script("window.innerWidth")).to eq(width)

      # Enlaces y "Más" de la fila (no los del desplegable), cada uno en su celda
      overflow = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("nav.fixed > div > a, nav.fixed > div > details > summary"))
          .map(el => {
            const cell = el.closest("nav.fixed > div > *").getBoundingClientRect();
            const box = el.getBoundingClientRect();
            return { label: el.textContent.trim(), scroll: el.scrollWidth, client: el.clientWidth,
                     left: box.left - cell.left, right: cell.right - box.right };
          })
      JS
      expect(overflow.size).to eq(4)
      overflow.each do |item|
        expect(item["scroll"]).to be <= item["client"], "#{item["label"]} desborda (#{item["scroll"]} > #{item["client"]})"
        expect(item["left"]).to be >= 0
        expect(item["right"]).to be >= 0
      end
      expect_no_horizontal_scroll
      page.save_screenshot(Rails.root.join("tmp/capybara/bottom_nav_#{width}.png").to_s) if ENV["SCREENSHOTS"]
    end
  end
end
