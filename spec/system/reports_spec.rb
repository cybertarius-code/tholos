require "rails_helper"

# Informes (IT-10, F3)
RSpec.describe "Reports", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "reports@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:groceries) { household.categories.find_by!(name: "Alimentación") }
  let(:leisure) { household.categories.find_by!(name: "Ocio") }
  let(:salary) { household.categories.find_by!(name: "Nómina") }

  before { travel_to Date.new(2026, 12, 8) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  def emulate_mobile
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844,
                                                                           deviceScaleFactor: 2, mobile: true)
  end

  def expect_no_horizontal_scroll
    scroll_width, inner_width = page.evaluate_script(
      "document.documentElement.scrollWidth + ',' + window.innerWidth"
    ).split(",").map(&:to_i)
    expect(scroll_width).to be <= inner_width
  end

  def movement(cents, category, date)
    create(:transaction, account: checking, category: category, amount_cents: cents, date: date)
  end

  after do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  rescue Selenium::WebDriver::Error::WebDriverError
    nil
  end

  it "abre el informe del mes desde la navegación, con el donut, y cambia de mes (US-0305)" do
    cinema = household.categories.create!(name: "Cine", parent: leisure, color: "plum", icon: "leisure")
    movement(250_000, salary, Date.new(2026, 12, 1))
    movement(-30_000, groceries, Date.new(2026, 12, 2))
    movement(-1_200, cinema, Date.new(2026, 12, 3))
    movement(-800, leisure, Date.new(2026, 12, 4))
    movement(-20_000, groceries, Date.new(2026, 11, 28))

    sign_in
    within("aside") { click_link I18n.t("navigation.reports") }

    expect(page).to have_current_path(monthly_report_path("2026-12"))
    expect(page).to have_css("h2", text: "Diciembre 2026")
    within("[data-figure='expense_cents']") do
      expect(page).to have_content("320,00 €")
      expect(page).to have_content("+120,00 € (+60 %) frente a noviembre 2026")
    end
    expect(page).to have_css("canvas[role='img'][aria-label*='Alimentación']")
    within("[data-report-group='lifestyle']") do
      expect(page).to have_content("Cine")
      expect(page).to have_content("Ocio (general)")
    end

    find("a[aria-label='#{I18n.t("reports.monthly.go_to", month: "noviembre 2026")}']").click
    expect(page).to have_current_path(monthly_report_path("2026-11"))
    within("[data-figure='expense_cents']") { expect(page).to have_content("200,00 €") }
  end

  it "se lee en 390 px sin scroll horizontal" do
    movement(-30_000, groceries, Date.new(2026, 12, 2))
    movement(250_000, salary, Date.new(2026, 12, 1))
    sign_in
    emulate_mobile
    visit monthly_report_path("2026-12")

    expect(page).to have_css("canvas[role='img']")
    expect_no_horizontal_scroll
  end

  it "pasa al informe anual con la pestaña Año, con barras y tabla por mes (US-0306)" do
    movement(250_000, salary, Date.new(2026, 12, 1))
    movement(-30_000, groceries, Date.new(2026, 12, 2))
    movement(-20_000, groceries, Date.new(2026, 11, 28))
    sign_in
    emulate_mobile
    visit monthly_report_path("2026-12")
    click_link I18n.t("reports.tabs.yearly")

    expect(page).to have_current_path(yearly_report_path(2026))
    within("[data-figure='expense_cents']") { expect(page).to have_content("500,00 €") }
    expect(page).to have_css("canvas[role='img'][aria-label*='2026']", count: 2)
    find("summary", text: I18n.t("reports.yearly.months.table")).click
    expect(page).to have_link("Noviembre", href: monthly_report_path("2026-11"))
    expect_no_horizontal_scroll
  end
end
