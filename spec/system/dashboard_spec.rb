require "rails_helper"

# Dashboard principal (US-0307)
RSpec.describe "Dashboard", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "dashboard@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 150_000) }
  let(:groceries) { household.categories.find_by!(name: "Alimentación") }
  let(:restaurants) { household.categories.find_by!(name: "Restaurantes") }
  let(:salary) { household.categories.find_by!(name: "Nómina") }

  before { travel_to Date.new(2026, 12, 9) }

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

  after do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  rescue Selenium::WebDriver::Error::WebDriverError
    nil
  end

  before do
    create(:account, :credit_card, household: household, name: "Visa", opening_balance_cents: -20_000)
    create(:transaction, account: checking, category: salary, amount_cents: 250_000, date: Date.new(2026, 12, 1), payee: "Empresa")
    create(:transaction, account: checking, category: groceries, amount_cents: -9_000, date: Date.new(2026, 12, 3), payee: "Mercadona")
    create(:transaction, account: checking, category: restaurants, amount_cents: -6_000, date: Date.new(2026, 12, 5))
    budget = household.budgets.create!(month: Date.new(2026, 12, 1))
    budget.lines.create!(category_id: groceries.id, amount_cents: 10_000)
    budget.lines.create!(category_id: restaurants.id, amount_cents: 5_000)
    fund = create(:goal, :sinking_fund, household: household, name: "Seguro del coche", target_cents: 60_000)
    Contribution.create!(goal: fund, amount_input: "50", date: Date.new(2026, 12, 1))
  end

  it "enseña las tarjetas y cada una lleva a su detalle; en 390 px sin scroll horizontal" do
    sign_in
    emulate_mobile
    visit dashboard_path

    within("[data-card='dashboard_balance']") do
      expect(page).to have_content("3.850,00 €")
      expect(page).to have_content("Tarjetas y préstamos: −200,00 €")
    end
    within("[data-card='dashboard_month']") do
      expect(page).to have_content("Diciembre 2026")
      expect(page).to have_content("2.350,00 €")
    end
    within("[data-card='dashboard_budget']") do
      expect(page).to have_css("li[data-state='over']", text: "Restaurantes")
      expect(page).to have_css("li[data-state='warning']", text: "Alimentación")
      expect(page.all("li").map { |item| item.text.split("\n").first }).to eq(%w[ Restaurantes Alimentación ])
    end
    within("[data-card='dashboard_recent']") { expect(page).to have_content("Mercadona") }
    within("[data-card='dashboard_goals']") do
      expect(page).to have_css("[data-count='on_track']", text: "1 en curso")
      expect(page).to have_css("li[data-state='on_track']", text: "Seguro del coche")
    end
    within("[data-card='dashboard_balance']") do
      expect(page).to have_content("Asignado a huchas\n50,00 €")
      expect(page).to have_content("Disponible sin huchas\n3.800,00 €")
    end
    expect(page).to have_css("#upcoming_payments_title")

    scroll_width, inner_width = page.evaluate_script("document.documentElement.scrollWidth + ',' + window.innerWidth").split(",").map(&:to_i)
    expect(scroll_width).to be <= inner_width

    within("[data-card='dashboard_budget']") { click_link I18n.t("dashboard.budget.link") }
    expect(page).to have_current_path(budget_path("2026-12"))
  end

  it "el conmutador de vencimientos sigue recargando solo su tarjeta" do
    sign_in
    click_link I18n.t("recurring_payments.upcoming.days", count: 30)

    expect(page).to have_current_path(dashboard_path(dias: 30))
    expect(page).to have_css("[data-card='dashboard_balance']")
  end

  it "sin metas, la tarjeta ofrece crear la primera (US-0410)" do
    Contribution.delete_all
    Goal.delete_all
    sign_in

    within("[data-card='dashboard_goals']") { click_link I18n.t("dashboard.goals.new") }
    expect(page).to have_current_path(new_goal_path)
  end
end
