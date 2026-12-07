require "rails_helper"

RSpec.describe "Recurring payments", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente Sabadell") }
  let!(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let!(:subscriptions) { create(:category, household: household, name: "Suscripciones") }

  before { travel_to Date.new(2026, 12, 1) }

  def payment_params(**overrides)
    { recurring_payment: { name: "Netflix", flow: "expense", kind: "subscription", amount_input: "13,99",
                           account_id: checking.id, category_id: subscriptions.id, frequency: "monthly",
                           starts_on: "2026-12-05", ends_on: "", priority: "", notes: "" }.merge(overrides) }
  end

  it "sin sesión redirige al login" do
    get recurring_payments_path

    expect(response).to redirect_to(new_session_path)
  end

  context "con sesión" do
    before { sign_in_as(user) }

    it "GET /recurrentes lista los pagos por próximo vencimiento" do
      create(:recurring_payment, household: household, account: checking, name: "Seguro", starts_on: Date.new(2027, 3, 1))
      create(:recurring_payment, household: household, account: checking, name: "Netflix", starts_on: Date.new(2026, 12, 5))
      create(:recurring_payment, :transfer, household: household, account: checking, to_account: savings,
                                            name: "Ahorro mensual", starts_on: Date.new(2026, 12, 28))

      get recurring_payments_path

      expect(response).to have_http_status(:ok)
      expect(response.body.index("Netflix")).to be < response.body.index("Ahorro mensual")
      expect(response.body.index("Ahorro mensual")).to be < response.body.index("Seguro")
      expect(response.body).to include("Corriente Sabadell → Ahorro")
    end

    it "GET /recurrentes sin pagos muestra el estado vacío" do
      get recurring_payments_path

      expect(response.body).to include(I18n.t("recurring_payments.index.empty"))
    end

    it "GET /recurrentes/nuevo muestra el formulario" do
      get new_recurring_payment_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("recurring_payments.new.title"))
    end

    it "POST crea una suscripción mensual que vence en la fecha de inicio" do
      expect { post recurring_payments_path, params: payment_params }.to change(RecurringPayment, :count).by(1)

      expect(response).to redirect_to(recurring_payments_path)
      expect(RecurringPayment.last).to have_attributes(
        household_id: household.id, amount_cents: 1_399, kind: "subscription", interval_unit: "month",
        interval_count: 1, category_id: subscriptions.id
      )
    end

    it "POST genera ya el movimiento programado que cae dentro de la antelación (US-0203)" do
      post recurring_payments_path, params: payment_params

      payment = RecurringPayment.last
      expect(Transaction.where(recurring_payment_id: payment.id).sole)
        .to have_attributes(amount_cents: -1_399, date: Date.new(2026, 12, 5), status: "scheduled")
      expect(payment.next_due_on).to eq(Date.new(2027, 1, 5))
    end

    it "POST de una transferencia la guarda sin categoría ni tipo factura/suscripción" do
      post recurring_payments_path, params: payment_params(name: "Ahorro mensual", flow: "transfer", amount_input: "300",
                                                           to_account_id: savings.id)

      expect(response).to redirect_to(recurring_payments_path)
      expect(RecurringPayment.last).to have_attributes(flow: "transfer", to_account_id: savings.id,
                                                       category_id: nil, kind: nil, amount_cents: 30_000)
    end

    it "POST sin importe, con importe 0, con la misma cuenta o con otra moneda muestra el error y no guarda" do
      dollars = create(:account, household: household, currency: "USD")
      invalid = [
        payment_params(amount_input: ""),
        payment_params(amount_input: "0"),
        payment_params(flow: "transfer", to_account_id: checking.id),
        payment_params(flow: "transfer", to_account_id: dollars.id)
      ]

      invalid.each do |params|
        expect { post recurring_payments_path, params: params }.not_to change(RecurringPayment, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include('aria-invalid="true"')
      end
    end

    it "PATCH cambia importe y frecuencia y vuelve a la lista" do
      payment = create(:recurring_payment, household: household, account: checking)

      patch recurring_payment_path(payment), params: payment_params(amount_input: "15,99", frequency: "yearly")

      expect(response).to redirect_to(recurring_payments_path)
      # El 05/12 cae dentro de la antelación: se genera al guardar y el vencimiento pasa al año siguiente
      expect(payment.reload).to have_attributes(amount_cents: 1_599, interval_unit: "year", next_due_on: Date.new(2027, 12, 5))
      expect(Transaction.where(recurring_payment_id: payment.id).pluck(:date, :amount_cents))
        .to eq([ [ Date.new(2026, 12, 5), -1_599 ] ])
    end

    it "PATCH inválido vuelve a mostrar el formulario" do
      payment = create(:recurring_payment, household: household, account: checking)

      patch recurring_payment_path(payment), params: payment_params(name: "")

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "devuelve 404 con un pago de otro hogar" do
      foreign = create(:recurring_payment)

      get edit_recurring_payment_path(foreign)
      expect(response).to have_http_status(:not_found)

      patch recurring_payment_path(foreign), params: payment_params
      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.name).not_to eq("Netflix")
    end

    it "no acepta una cuenta de otro hogar" do
      foreign_account = create(:account)

      post recurring_payments_path, params: payment_params(account_id: foreign_account.id)

      expect(response).to have_http_status(:unprocessable_content)
      expect(RecurringPayment.count).to eq(0)
    end

    it "da de alta una prueba gratuita sin generar cargos y la lista dice hasta cuándo (US-0208)" do
      post recurring_payments_path, params: payment_params(name: "Disney+", priority: "trial", trial_ends_on: "2026-12-10",
                                                           starts_on: "2026-12-03")

      payment = household.recurring_payments.find_by!(name: "Disney+")
      expect(Transaction.where(recurring_payment_id: payment.id)).to be_empty
      follow_redirect!
      expect(response.body).to include("Prueba hasta el 10/12")
    end

    it "la prioridad de prueba sin fecha de fin no se guarda (US-0208)" do
      post recurring_payments_path, params: payment_params(priority: "trial", trial_ends_on: "")

      expect(response).to have_http_status(:unprocessable_content)
      expect(household.recurring_payments).to be_empty
    end
  end
end
