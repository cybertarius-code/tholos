require "rails_helper"

# Registrar pago (US-0204) desde la lista de movimientos
RSpec.describe "Transaction payments", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "payments@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente BBVA", opening_balance_cents: 100_000) }
  let!(:visa) { create(:account, :credit_card, household: household, name: "Visa", opening_balance_cents: -45_000) }

  before { travel_to Date.new(2026, 12, 6) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "registra el pago de la Visa por el importe real y el saldo cuadra sin recargar la página" do
    payment = household.recurring_payments.create!(name: "Pago Visa", flow: "transfer", account_id: checking.id,
                                                   to_account_id: visa.id, amount_input: "450", frequency: "monthly",
                                                   starts_on: Date.new(2026, 12, 5))
    payment.generate_scheduled!

    sign_in
    visit transactions_path(account_id: checking.id, month: "2026-12")
    within("tr", text: I18n.t("transactions.statuses.scheduled")) do
      click_link I18n.t("transactions.payments.new.title")
    end

    within("dialog") do
      expect(page).to have_field("Importe", with: "450,00")
      fill_in "Importe", with: "512,30"
      click_button I18n.t("transactions.payments.new.submit")
    end

    expect(page).to have_content(I18n.t("transactions.payments.create.success"))
    expect(page).to have_no_css("dialog[open]")
    expect(page).to have_no_link(I18n.t("transactions.payments.new.title"))
    expect(page).to have_content("487,70 €")
    expect(visa.balance_cents).to eq(-45_000 + 51_230)
  end
end
