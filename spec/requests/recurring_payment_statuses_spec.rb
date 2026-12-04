require "rails_helper"

# Pausar, reanudar y cancelar desde la lista (US-0207)
RSpec.describe "Recurring payment statuses", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente") }
  let!(:payment) do
    household.recurring_payments.create!(name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "40",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 20))
  end

  before do
    travel_to Date.new(2026, 12, 4)
    sign_in_as(user)
  end

  it "la lista tiene pestañas con el número de pagos de cada estado" do
    household.recurring_payments.create!(name: "HBO", flow: "expense", account_id: checking.id, amount_input: "9",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 20)).update_column(:status, "paused")

    get recurring_payments_path
    expect(response.body).to include("Gimnasio").and(include(%(aria-current="page")))
    expect(response.body).not_to include("HBO")

    get recurring_payments_path(estado: "paused")
    expect(response.body).to include("HBO")
    expect(response.body).not_to include("Gimnasio")
  end

  it "pausa sin preguntar si no hay programados pendientes" do
    patch recurring_payment_status_path(payment), params: { status: "paused" }

    expect(response).to redirect_to(recurring_payments_path(estado: "paused"))
    expect(payment.reload).to be_paused
  end

  context "con un programado pendiente" do
    before do
      payment.update!(starts_on: Date.new(2026, 12, 6))
      payment.generate_scheduled!
    end

    it "pregunta antes de pausar" do
      patch recurring_payment_status_path(payment), params: { status: "paused" }
      expect(response).to redirect_to(edit_recurring_payment_status_path(payment, status: "paused"))
      expect(payment.reload).to be_active

      get edit_recurring_payment_status_path(payment, status: "paused")
      expect(response.body).to include(I18n.t("recurring_payments.statuses.edit.delete.paused"),
                                       I18n.t("recurring_payments.statuses.edit.keep.paused"), "40,00 €")
    end

    it "cancela borrando los programados" do
      patch recurring_payment_status_path(payment), params: { status: "cancelled", scheduled: "delete" }

      expect(payment.reload).to be_cancelled
      expect(payment.pending_scheduled).to be_empty
    end

    it "pausa dejando los programados" do
      patch recurring_payment_status_path(payment), params: { status: "paused", scheduled: "keep" }

      expect(payment.reload).to be_paused
      expect(payment.pending_scheduled.count).to eq(1)
    end
  end

  it "reanuda un pago pausado" do
    payment.update_column(:status, "paused")

    patch recurring_payment_status_path(payment), params: { status: "active" }
    expect(response).to redirect_to(recurring_payments_path(estado: "active"))
    expect(payment.reload).to be_active
  end

  it "un estado desconocido o igual al actual no se acepta" do
    patch recurring_payment_status_path(payment), params: { status: "deleted" }
    expect(response).to have_http_status(:bad_request)

    patch recurring_payment_status_path(payment), params: { status: "active" }
    expect(response).to have_http_status(:bad_request)
  end

  it "no cambia el estado de un pago de otro hogar" do
    other = create(:recurring_payment)

    patch recurring_payment_status_path(other), params: { status: "paused" }
    expect(response).to have_http_status(:not_found)
    expect(other.reload).to be_active
  end

  it "borra un pago sin movimientos y rechaza uno con movimientos" do
    delete recurring_payment_path(payment)
    expect(response).to redirect_to(recurring_payments_path(estado: "active"))
    expect(RecurringPayment.exists?(payment.id)).to be(false)

    used = household.recurring_payments.create!(name: "Luz", flow: "expense", account_id: checking.id, amount_input: "60",
                                                frequency: "monthly", starts_on: Date.new(2026, 12, 6))
    used.generate_scheduled!
    delete recurring_payment_path(used)
    expect(response).to redirect_to(edit_recurring_payment_path(used))
    expect(RecurringPayment.exists?(used.id)).to be(true)
  end
end
