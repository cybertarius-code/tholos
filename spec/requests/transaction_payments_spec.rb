require "rails_helper"

# Registrar pago (US-0204)
RSpec.describe "Transaction payments", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:visa) { create(:account, :credit_card, household: household, name: "Visa") }
  let(:modal) { { "Turbo-Frame" => "modal" } }
  let!(:movement) { create(:transaction, :scheduled, account: visa, amount_cents: -1_399, payee: "Netflix", date: Date.new(2026, 12, 5)) }

  before do
    travel_to Date.new(2026, 12, 6)
    sign_in_as(user)
  end

  it "abre el formulario en el modal, sin pestañas, con el importe previsto y la fecha del programado" do
    get new_transaction_payment_path(movement), headers: modal

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(%(<turbo-frame id="modal">), I18n.t("transactions.payments.new.title"), "13,99", "2026-12-05")
    expect(response.body).not_to include(I18n.t("quick_movement.tabs.transfer"))
  end

  it "un movimiento ya conciliado no se ofrece" do
    movement.update!(status: "cleared")

    get new_transaction_payment_path(movement), headers: modal
    expect(response).to have_http_status(:not_found)
  end

  it "un movimiento de otro hogar da 404" do
    other = create(:transaction, :scheduled)

    get new_transaction_payment_path(other)
    expect(response).to have_http_status(:not_found)
    post transaction_payment_path(other), params: { transaction: { amount_input: "1", date: "2026-12-05" } }
    expect(response).to have_http_status(:not_found)
    expect(other.reload).to be_scheduled
  end

  it "POST desde el modal concilia, cierra el modal y refresca la página" do
    post transaction_payment_path(movement), params: { transaction: { amount_input: "14,49", date: "2026-12-06" } },
                                             headers: modal.merge("Accept" => "text/vnd.turbo-stream.html")

    expect(response.media_type).to eq("text/vnd.turbo-stream.html")
    expect(response.body).to include(%(action="refresh"), I18n.t("transactions.payments.create.success"))
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: -1_449, date: Date.new(2026, 12, 6))
  end

  it "doble envío: el segundo no cambia nada" do
    2.times do |index|
      post transaction_payment_path(movement), params: { transaction: { amount_input: index.zero? ? "13,99" : "50", date: "2026-12-05" } }
    end

    expect(response).to redirect_to(account_path(visa))
    expect(movement.reload).to have_attributes(status: "cleared", amount_cents: -1_399)
  end

  it "con un importe inválido vuelve a mostrar el formulario" do
    post transaction_payment_path(movement), params: { transaction: { amount_input: "", date: "2026-12-05" } }, headers: modal

    expect(response).to have_http_status(:unprocessable_content)
    expect(movement.reload).to be_scheduled
  end

  it "la lista de movimientos ofrece Registrar pago solo en los programados" do
    cleared = create(:transaction, account: visa, payee: "Mercadona", date: Date.new(2026, 12, 3))

    get transactions_path(month: "2026-12")

    expect(response.body).to include(new_transaction_payment_path(movement))
    expect(response.body).not_to include(new_transaction_payment_path(cleared))
  end
end
