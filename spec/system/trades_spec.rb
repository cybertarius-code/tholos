require "rails_helper"

RSpec.describe "Trades", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "trades@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "compra desde la cuenta de inversión y vende parte desde la posición (US-0502)" do
    broker = create(:account, household: household, name: "Broker", kind: "investment", opening_balance_cents: 200_000)
    create(:security, household: household, name: "Vanguard FTSE All-World", symbol: "VWCE")
    sign_in
    visit account_path(broker)
    click_link I18n.t("accounts.show.new_trade")

    select "Vanguard FTSE All-World (VWCE) · EUR", from: "Valor"
    fill_in "Cantidad", with: "10"
    fill_in "Importe", with: "950"
    fill_in "Comisión", with: "1"
    click_button I18n.t("trades.form.submit")
    expect(page).to have_content(I18n.t("trades.create.success.buy"))
    expect(page).to have_css("[data-figure='quantity']", text: "10")
    expect(page).to have_css("[data-figure='cost']", text: "951,00 €")

    click_link I18n.t("holdings.show.new_trade")
    choose "Venta", allow_label_click: true
    fill_in "Cantidad", with: "4"
    fill_in "Importe", with: "420"
    click_button I18n.t("trades.form.submit")

    expect(page).to have_content(I18n.t("trades.create.success.sell"))
    expect(page).to have_css("[data-figure='quantity']", text: "6")
    expect(page).to have_css("[data-figure='average_cost']", text: "95,10 €")
    expect(page).to have_css("[data-figure='realized_gain']", text: "39,60 €")
  end
end
