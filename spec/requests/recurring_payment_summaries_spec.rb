require "rails_helper"

# Coste mensual y anual (US-0206)
RSpec.describe "Recurring payment summaries", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente") }

  before do
    travel_to Date.new(2026, 12, 4)
    sign_in_as(user)
  end

  it "muestra los totales y destaca lo que hay que revisar" do
    household.recurring_payments.create!(name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "10",
                                         frequency: "weekly", starts_on: Date.new(2026, 12, 7), priority: "cancel_now")

    get recurring_payments_summary_path
    expect(response.body).to include("43,33 €", "520,00 €", I18n.t("recurring_payments.summaries.show.to_review"),
                                     I18n.t("recurring_payments.priorities.cancel_now"))
  end

  it "sin gastos activos lo dice" do
    get recurring_payments_summary_path
    expect(response.body).to include(I18n.t("recurring_payments.summaries.show.empty"))
  end

  it "no suma los pagos de otro hogar" do
    create(:recurring_payment, name: "Ajeno", amount_cents: 99_900)

    get recurring_payments_summary_path
    expect(response.body).not_to include("999,00")
  end
end
