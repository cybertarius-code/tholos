require "rails_helper"

RSpec.describe "Net worth", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "networth@example.com", password: password) }

  it "registra el patrimonio y dibuja su evolución con selector de rango (US-0508, US-0509)" do
    household = Household.joins(:memberships).find_by!(memberships: { user_id: user.id })
    create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000, opening_date: Date.current.prev_year)
    create(:net_worth_snapshot, household: household, date: Date.current.prev_month(30), assets_cents: 100_000)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    visit net_worth_path
    expect(page).to have_css("[data-history-notice]")
    click_button I18n.t("net_worth.show.register")
    expect(page).to have_content(I18n.t("net_worth.captures.create.success"))

    visit net_worth_path
    click_link I18n.t("net_worth.history.ranges.todo")
    expect(page).to have_css("#evolucion [aria-current='page']", text: I18n.t("net_worth.history.ranges.todo"))
    expect(page).to have_no_css("[data-history-notice]")
    # Chart.js ha dibujado: fija el tamaño del canvas
    expect(page).to have_css("[data-controller='net-worth-chart'] canvas[style*='height']")
  end
end
