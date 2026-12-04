require "rails_helper"

# Próximos vencimientos (US-0202): dashboard, calendario y "generar y registrar"
RSpec.describe "Upcoming payments", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 100_000) }
  let(:modal) { { "Turbo-Frame" => "modal" } }

  before do
    travel_to Date.new(2026, 12, 4)
    sign_in_as(user)
  end

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                           frequency: "monthly", starts_on: Date.new(2026, 12, 7) }.merge(attributes))
  end

  describe "dashboard" do
    before do
      create_payment(name: "Netflix", starts_on: Date.new(2026, 12, 7))
      create_payment(name: "Seguro coche", amount_input: "300", starts_on: Date.new(2026, 12, 24))
    end

    it "muestra los próximos 7 días por defecto" do
      get dashboard_path

      expect(response.body).to include(I18n.t("recurring_payments.upcoming.title"), "Netflix", "vence en 3 días", "−13,99 €")
      expect(response.body).not_to include("Seguro coche")
    end

    it "con dias=30 muestra los dos y el total que sale" do
      get dashboard_path(dias: 30)

      expect(response.body).to include("Netflix", "Seguro coche", "−313,99 €")
      expect(response.body.index("Netflix")).to be < response.body.index("Seguro coche")
    end

    it "un periodo desconocido vuelve a 7 días" do
      get dashboard_path(dias: 365)
      expect(response.body).not_to include("Seguro coche")
    end

    it "sin vencimientos ofrece crear un pago recurrente" do
      household.recurring_payments.update_all(status: "cancelled")

      get dashboard_path
      expect(response.body).to include(I18n.t("recurring_payments.upcoming.empty", count: 7), new_recurring_payment_path)
    end

    it "no ve los pagos de otro hogar" do
      other = create(:recurring_payment, name: "Ajeno", starts_on: Date.new(2026, 12, 5))

      get dashboard_path
      expect(response.body).not_to include(other.name)
    end
  end

  describe "calendario" do
    it "muestra los vencimientos del mes pedido" do
      create_payment(name: "Netflix", starts_on: Date.new(2026, 12, 7))

      get recurring_payments_calendar_path(mes: "2027-01")
      expect(response.body).to include("Enero 2027", "Netflix", %(data-date="2027-01-07"))
      expect(response.body).to include(recurring_payments_calendar_path(mes: "2026-12"), recurring_payments_calendar_path(mes: "2027-02"))
    end

    it "un mes mal escrito vuelve al actual" do
      get recurring_payments_calendar_path(mes: "nope")
      expect(response.body).to include("Diciembre 2026")
    end
  end

  describe "generar y registrar" do
    let!(:payment) { create_payment(name: "Seguro", amount_input: "300", starts_on: Date.new(2026, 12, 20)) }

    it "abre el modal con el importe estimado" do
      get new_recurring_payment_payment_path(payment), headers: modal

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(<turbo-frame id="modal">), "300,00", "2026-12-04")
    end

    it "registra el pago, cierra el modal y avanza next_due_on" do
      post recurring_payment_payment_path(payment), headers: modal, as: :turbo_stream,
           params: { transaction: { amount_input: "310", date: "2026-12-04" } }

      expect(response.body).to include(I18n.t("transactions.payments.create.success"))
      expect(Transaction.find_by!(recurring_payment_id: payment.id)).to have_attributes(status: "cleared", amount_cents: -31_000)
      expect(payment.reload.next_due_on).to eq(Date.new(2027, 1, 20))
    end

    it "con un importe no válido vuelve a enseñar el formulario sin guardar nada" do
      post recurring_payment_payment_path(payment), headers: modal,
           params: { transaction: { amount_input: "", date: "2026-12-04" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(Transaction.where(recurring_payment_id: payment.id)).to be_empty
    end

    it "un pago pausado no se ofrece" do
      payment.update_column(:status, "paused")

      get new_recurring_payment_payment_path(payment), headers: modal
      expect(response).to have_http_status(:not_found)
    end

    it "no registra el pago de otro hogar" do
      other = create(:recurring_payment, starts_on: Date.new(2026, 12, 20))

      post recurring_payment_payment_path(other), params: { transaction: { amount_input: "1", date: "2026-12-04" } }
      expect(response).to have_http_status(:not_found)
    end
  end
end
