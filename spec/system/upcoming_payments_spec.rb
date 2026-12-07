require "rails_helper"

# Próximos vencimientos (US-0202): tarjeta del dashboard y calendario
RSpec.describe "Upcoming payments", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "upcoming@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente BBVA", opening_balance_cents: 100_000) }
  let!(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }

  before do
    travel_to Date.new(2026, 12, 4)
    household.recurring_payments.create!(name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 7))
    household.recurring_payments.create!(name: "Seguro coche", flow: "expense", account_id: checking.id, amount_input: "300",
                                         frequency: "yearly", starts_on: Date.new(2026, 12, 24))
    household.recurring_payments.create!(name: "Ahorro mensual", flow: "transfer", account_id: checking.id,
                                         to_account_id: savings.id, amount_input: "300", frequency: "monthly",
                                         starts_on: Date.new(2026, 12, 28))
  end

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "pasa de 7 a 30 días sin salir del dashboard y registra el seguro desde la tarjeta" do
    sign_in

    within("#upcoming_payments") do
      expect(page).to have_content("Netflix")
      expect(page).to have_content("vence en 3 días")
      expect(page).to have_no_content("Seguro coche")

      click_link "30 días"
      expect(page).to have_content("Seguro coche")
      expect(page).to have_content("Corriente BBVA → Ahorro")
      expect(page).to have_content("−313,99 €")
    end
    expect(page).to have_current_path(dashboard_path(dias: 30))

    find("a[aria-label='#{I18n.t("recurring_payments.upcoming.pay_named", name: "Seguro coche")}']").click
    within("dialog") do
      expect(page).to have_field("Importe", with: "300,00")
      fill_in "Importe", with: "289,90"
      click_button I18n.t("transactions.payments.new.submit")
    end

    expect(page).to have_content(I18n.t("transactions.payments.create.success"))
    expect(page).to have_no_css("dialog[open]")
    within("#upcoming_payments") { expect(page).to have_no_content("Seguro coche") }
    expect(checking.balance_cents).to eq(100_000 - 28_990)
  end

  it "salta el Netflix de este mes desde la tarjeta (US-0205)" do
    sign_in

    accept_confirm do
      find("button[aria-label='#{I18n.t("recurring_payments.upcoming.skip_named", name: "Netflix", date: "7 dic 2026")}']").click
    end

    expect(page).to have_content(I18n.t("recurring_payments.skips.create.success", name: "Netflix", date: "7 de diciembre de 2026"))
    within("#upcoming_payments") { expect(page).to have_no_content("Netflix") }
    expect(household.recurring_payments.find_by!(name: "Netflix").next_due_on).to eq(Date.new(2027, 1, 7))
  end

  context "en móvil (390 px)" do
    before do
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844,
                                                                             deviceScaleFactor: 2, mobile: true)
    end

    after do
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

    it "el dashboard y el calendario caben sin scroll horizontal; el calendario es una lista por días" do
      sign_in
      click_link "30 días"
      expect(page).to have_content("Seguro coche")
      expect_no_horizontal_scroll
      page.save_screenshot(Rails.root.join("tmp/capybara/upcoming_dashboard_390.png").to_s) if ENV["SCREENSHOTS"]

      click_link I18n.t("recurring_payments.upcoming.calendar")
      expect(page).to have_content("Diciembre 2026")
      expect(page).to have_css("h3", text: "Lunes, 7 de diciembre de 2026")
      expect(page).to have_no_css("table", visible: true)
      expect_no_horizontal_scroll
      page.save_screenshot(Rails.root.join("tmp/capybara/upcoming_calendar_390.png").to_s) if ENV["SCREENSHOTS"]

      click_link I18n.t("recurring_payments.calendars.show.next")
      expect(page).to have_content("Enero 2027")
      expect(page).to have_css("h3", text: "Jueves, 7 de enero de 2027")
    end
  end
end
