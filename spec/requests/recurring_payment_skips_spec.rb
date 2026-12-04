require "rails_helper"

# Saltar una ocurrencia (US-0205)
RSpec.describe "Recurring payment skips", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente") }
  let!(:payment) do
    household.recurring_payments.create!(name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "40",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 6))
  end

  before do
    travel_to Date.new(2026, 12, 4)
    payment.generate_scheduled!
    sign_in_as(user)
  end

  it "salta desde el dashboard y vuelve a él" do
    post recurring_payment_skips_path(payment), params: { date: "2026-12-06" }, headers: { "Referer" => dashboard_url }

    expect(response).to redirect_to(dashboard_url)
    expect(Transaction.where(recurring_payment_id: payment.id)).to be_empty
    expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 6))
  end

  it "la tarjeta y la ficha del pago ofrecen Saltar" do
    get dashboard_path
    expect(response.body).to include(recurring_payment_skips_path(payment), %(value="2026-12-06"))

    get edit_recurring_payment_path(payment)
    expect(response.body).to include(I18n.t("recurring_payments.edit.upcoming"), recurring_payment_skips_path(payment))
  end

  it "una ocurrencia registrada no se salta" do
    Transaction.find_by!(recurring_payment_id: payment.id).record_payment(amount_input: "40", date: "2026-12-04")

    post recurring_payment_skips_path(payment), params: { date: "2026-12-06" }
    expect(flash[:error]).to eq(I18n.t("recurring_payments.skips.create.not_skippable"))
    expect(RecurringPaymentSkip.count).to eq(0)
  end

  it "una fecha mal escrita es 400 y un pago de otro hogar, 404" do
    post recurring_payment_skips_path(payment), params: { date: "mañana" }
    expect(response).to have_http_status(:bad_request)

    other = create(:recurring_payment, starts_on: Date.new(2026, 12, 6))
    post recurring_payment_skips_path(other), params: { date: "2026-12-06" }
    expect(response).to have_http_status(:not_found)
  end
end
