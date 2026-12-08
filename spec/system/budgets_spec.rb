require "rails_helper"

# Presupuesto mensual (IT-09, F3)
RSpec.describe "Budgets", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "budget@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:groceries) { household.categories.find_by!(name: "Alimentación") }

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

  after do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  rescue Selenium::WebDriver::Error::WebDriverError
    nil
  end

  it "crea el presupuesto de diciembre, añade una partida y la edita en línea (US-0301)" do
    groceries
    sign_in
    within("aside") { click_link I18n.t("navigation.budget") }
    expect(page).to have_content(I18n.t("budgets.show.empty", month: "diciembre 2026"))

    click_button I18n.t("budgets.show.create")
    expect(page).to have_content(I18n.t("budgets.create.success", month: "diciembre 2026"))

    select "Alimentación", from: I18n.t("budgets.lines.category")
    fill_in I18n.t("budgets.lines.amount"), with: "300"
    click_button I18n.t("budgets.lines.add")
    expect(page).to have_content(I18n.t("budgets.lines.create.success", name: "Alimentación"))

    find("a[aria-label='#{I18n.t("budgets.lines.edit_named", name: "Alimentación")}']").click
    fill_in I18n.t("budgets.lines.amount_for", name: "Alimentación"), with: "320,50"
    click_button I18n.t("budgets.lines.save")

    expect(page).to have_content(I18n.t("budgets.lines.update.success", name: "Alimentación"))
    expect(page).to have_content("320,50 €")
  end

  it "planifica enero copiando diciembre y ajusta una partida (US-0302)" do
    december = household.budgets.create!(month: Date.new(2026, 12, 1))
    december.lines.create!(category_id: groceries.id, amount_input: "300")
    restaurants = household.categories.find_by!(name: "Restaurantes")
    december.lines.create!(category_id: restaurants.id, amount_input: "120")

    sign_in
    visit budget_path("2027-01")
    click_button I18n.t("budgets.show.copy", month: "diciembre 2026")

    expect(page).to have_content(I18n.t("budgets.copies.create.success", count: 2, month: "diciembre 2026"))
    expect(page).to have_content("420,00 €")
    find("a[aria-label='#{I18n.t("budgets.lines.edit_named", name: "Restaurantes")}']").click
    fill_in I18n.t("budgets.lines.amount_for", name: "Restaurantes"), with: "150"
    click_button I18n.t("budgets.lines.save")
    expect(page).to have_content("450,00 €")
  end

  it "fija el objetivo de ingresos y ve el progreso (US-0304)" do
    household.budgets.create!(month: Date.new(2026, 12, 1))
    account = create(:account, household: household, name: "Corriente")
    salary = household.categories.find_by!(kind: "income", parent_id: nil, name: "Nómina")
    create(:transaction, account: account, category: salary, amount_cents: 210_000, date: Date.new(2026, 12, 1))

    sign_in
    visit budget_path("2026-12")
    find("summary", text: I18n.t("budgets.income_goal.set")).click
    fill_in I18n.t("budgets.income_goal.amount", currency: "EUR"), with: "3.000"
    click_button I18n.t("budgets.income_goal.save")

    expect(page).to have_content(I18n.t("budgets.update.success"))
    expect(page).to have_content("2.100,00 € de 3.000,00 € · 70 %")
    expect(page).to have_content(I18n.t("budgets.income_goal.missing", amount: "900,00 €"))
  end

  it "presupuesta el ahorro de enero y ve la transferencia como real (US-0310)" do
    checking = create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000)
    savings = create(:account, household: household, name: "Ahorro", kind: "savings")
    household.budgets.create!(month: Date.new(2026, 12, 1))
    Transfer.record!(household: household, from: checking, to: savings, amount_cents: 20_000, date: Date.new(2026, 12, 2))

    sign_in
    visit budget_path("2026-12")
    select "Ahorro · #{I18n.t("accounts.kinds.savings")}", from: I18n.t("budgets.savings.account")
    fill_in "savings_amount_input", with: "300"
    within("section[aria-labelledby=budget_savings_title]") { click_button I18n.t("budgets.lines.add") }

    within("section[aria-labelledby=budget_savings_title]") do
      expect(page).to have_content("200,00 € de 300,00 € · 67 %")
      expect(page).to have_content(I18n.t("budgets.states.on_track"))
    end
    # No suma al gasto presupuestado
    expect(page).to have_no_css("dd", text: "300,00 €")
  end

  it "ve un gasto sin partida y lo presupuesta desde la lista (US-0308)" do
    household.budgets.create!(month: Date.new(2026, 12, 1))
    account = create(:account, household: household, name: "Corriente")
    gifts = household.categories.find_by!(name: "Regalos y donaciones")
    create(:transaction, account: account, category: gifts, amount_cents: -3_000, date: Date.new(2026, 12, 4), payee: "Regalo de Ana")

    sign_in
    visit budget_path("2026-12")
    within("section[aria-labelledby=budget_unbudgeted_title]") do
      find("summary", text: "Regalos y donaciones").click
      expect(page).to have_content("Regalo de Ana")
      click_link I18n.t("budgets.unbudgeted.budget_it", name: "Regalos y donaciones")
    end

    # Recarga la misma página: esperar a la nueva antes de escribir
    expect(page).to have_current_path(/categoria=#{gifts.id}/)
    expect(page).to have_select(I18n.t("budgets.lines.category"), selected: "🎁 Regalos y donaciones")
    fill_in I18n.t("budgets.lines.amount"), with: "50"
    click_button I18n.t("budgets.lines.add")
    expect(page).to have_content(I18n.t("budgets.lines.create.success", name: "Regalos y donaciones"))
    expect(page).to have_content("30,00 € de 50,00 € · 60 %")
    expect(page).to have_content(I18n.t("budgets.unbudgeted.empty"))
  end

  it "cabe en móvil sin scroll horizontal, con partidas en cada estado (US-0303)" do
    budget = household.budgets.create!(month: Date.new(2026, 12, 1))
    account = create(:account, household: household, name: "Corriente")
    # Gastado: sin usar, en rango, cerca del límite, excedido
    spent = [ 0, 4_000, 17_000, 23_000 ]
    household.categories.expense.active.where(parent_id: nil).limit(4).each_with_index do |category, index|
      leaf = household.categories.find_by(parent_id: category.id) || category
      budget.lines.create!(category_id: leaf.id, amount_input: "200")
      create(:transaction, account: account, category: leaf, amount_cents: -spent[index], date: Date.new(2026, 12, 3)) if spent[index].positive?
    end

    emulate_mobile
    sign_in
    visit budget_path("2026-12")
    expect(page).to have_content(I18n.t("budgets.lines.title"))
    %w[ unused on_track warning over ].each { |state| expect(page).to have_css("[data-state=#{state}]") }
    expect_no_horizontal_scroll
    page.save_screenshot(Rails.root.join("tmp/capybara/budget_390.png").to_s) if ENV["SCREENSHOTS"]
  end
end
