require "rails_helper"

RSpec.describe RecurringPayment do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente Sabadell") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:subscriptions) { create(:category, household: household, name: "Suscripciones") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }

  def build_payment(**attributes)
    household.recurring_payments.new({ name: "Netflix", flow: "expense", account_id: checking.id,
                                       amount_input: "13,99", frequency: "monthly",
                                       starts_on: Date.new(2026, 12, 5) }.merge(attributes))
  end

  describe "alta" do
    it "guarda una suscripción mensual con el importe en positivo y vence en starts_on" do
      payment = build_payment(kind: "subscription", category_id: subscriptions.id)

      expect(payment.save).to be(true)
      expect(payment).to have_attributes(amount_cents: 1_399, currency: "EUR", interval_unit: "month",
                                         interval_count: 1, next_due_on: Date.new(2026, 12, 5), status: "active")
      expect(payment.signed_amount_cents).to eq(-1_399)
    end

    it "guarda la nómina como ingreso en positivo" do
      payment = build_payment(name: "Nómina", flow: "income", amount_input: "2.500", category_id: salary.id,
                              starts_on: Date.new(2026, 12, 27))

      expect(payment.save).to be(true)
      expect(payment.signed_amount_cents).to eq(250_000)
      expect(payment.next_due_on).to eq(Date.new(2026, 12, 27))
    end

    it "guarda una transferencia y descarta categoría y factura/suscripción" do
      payment = build_payment(name: "Ahorro mensual", flow: "transfer", amount_input: "300",
                              to_account_id: savings.id, category_id: subscriptions.id, kind: "bill")

      expect(payment.save).to be(true)
      expect(payment).to have_attributes(category_id: nil, kind: nil, to_account_id: savings.id)
    end

    it "descarta la cuenta destino y el tipo factura en un ingreso" do
      payment = build_payment(flow: "income", to_account_id: savings.id, kind: "bill")

      expect(payment.save).to be(true)
      expect(payment).to have_attributes(to_account_id: nil, kind: nil)
    end
  end

  describe "validaciones" do
    it "rechaza el importe vacío, cero o que no es un número" do
      expect(build_payment(amount_input: "").tap(&:valid?).errors.of_kind?(:amount, :blank)).to be(true)
      expect(build_payment(amount_input: "0").tap(&:valid?).errors.of_kind?(:amount, :must_be_positive)).to be(true)
      expect(build_payment(amount_input: "abc").tap(&:valid?).errors.of_kind?(:amount, :not_a_number)).to be(true)
    end

    it "rechaza en una transferencia la misma cuenta, otra moneda o sin destino" do
      dollars = create(:account, household: household, currency: "USD")

      expect(build_payment(flow: "transfer", to_account_id: checking.id).tap(&:valid?)
        .errors.of_kind?(:to_account_id, :same_as_from)).to be(true)
      expect(build_payment(flow: "transfer", to_account_id: dollars.id).tap(&:valid?)
        .errors.of_kind?(:to_account_id, :currency_mismatch)).to be(true)
      expect(build_payment(flow: "transfer").tap(&:valid?).errors.of_kind?(:to_account_id, :blank)).to be(true)
    end

    it "rechaza cuentas y categorías de otro hogar" do
      other = create(:household)
      foreign_account = create(:account, household: other)
      foreign_category = create(:category, household: other)

      expect(build_payment(account_id: foreign_account.id).tap(&:valid?).errors.of_kind?(:account_id, :invalid)).to be(true)
      expect(build_payment(category_id: foreign_category.id).tap(&:valid?).errors.of_kind?(:category_id, :invalid)).to be(true)
      expect(build_payment(flow: "transfer", to_account_id: foreign_account.id).tap(&:valid?)
        .errors.of_kind?(:to_account_id, :invalid)).to be(true)
    end

    it "rechaza una categoría de ingreso en un gasto" do
      expect(build_payment(category_id: salary.id).tap(&:valid?).errors.of_kind?(:category_id, :kind_mismatch)).to be(true)
    end

    it "rechaza una cuenta cerrada, una frecuencia desconocida y un fin anterior al inicio" do
      closed = create(:account, :closed, household: household)

      expect(build_payment(account_id: closed.id).tap(&:valid?).errors.of_kind?(:account_id, :closed)).to be(true)
      expect(build_payment(frequency: "daily")).not_to be_valid
      expect(build_payment(ends_on: Date.new(2026, 12, 1)).tap(&:valid?).errors.of_kind?(:ends_on, :before_start)).to be(true)
    end
  end

  describe "calendario" do
    it "a fin de mes vence el último día de los meses cortos (31/01 → 28/02 → 31/03 → 30/04)" do
      payment = build_payment(starts_on: Date.new(2027, 1, 31))

      expect(payment.occurrences_between(Date.new(2027, 1, 1), Date.new(2027, 4, 30)))
        .to eq([ Date.new(2027, 1, 31), Date.new(2027, 2, 28), Date.new(2027, 3, 31), Date.new(2027, 4, 30) ])
    end

    it "en año bisiesto vence el 29/02" do
      payment = build_payment(starts_on: Date.new(2028, 1, 31))

      expect(payment.occurrence_after(Date.new(2028, 1, 31))).to eq(Date.new(2028, 2, 29))
    end

    it "semanal cruzando el año" do
      payment = build_payment(frequency: "weekly", starts_on: Date.new(2026, 12, 24))

      expect(payment.occurrences_between(Date.new(2026, 12, 20), Date.new(2027, 1, 10)))
        .to eq([ Date.new(2026, 12, 24), Date.new(2026, 12, 31), Date.new(2027, 1, 7) ])
    end

    it "quincenal, trimestral y anual" do
      expect(build_payment(frequency: "biweekly").tap(&:valid?).occurrence_after(Date.new(2026, 12, 5)))
        .to eq(Date.new(2026, 12, 19))
      expect(build_payment(frequency: "quarterly", starts_on: Date.new(2026, 11, 30)).tap(&:valid?)
        .occurrences_between(Date.new(2026, 1, 1), Date.new(2027, 8, 31)))
        .to eq([ Date.new(2026, 11, 30), Date.new(2027, 2, 28), Date.new(2027, 5, 30), Date.new(2027, 8, 30) ])
      expect(build_payment(frequency: "yearly", starts_on: Date.new(2028, 2, 29)).tap(&:valid?)
        .occurrence_after(Date.new(2028, 2, 29))).to eq(Date.new(2029, 2, 28))
    end

    it "no pasa de ends_on" do
      payment = build_payment(ends_on: Date.new(2027, 2, 5)).tap(&:valid?)

      expect(payment.occurrences_between(Date.new(2026, 1, 1), Date.new(2027, 12, 31)))
        .to eq([ Date.new(2026, 12, 5), Date.new(2027, 1, 5), Date.new(2027, 2, 5) ])
      expect(payment.occurrence_after(Date.new(2027, 2, 5))).to be_nil
    end
  end

  describe "edición" do
    let(:payment) { build_payment.tap(&:save!) }

    it "cambiar el importe no mueve el vencimiento" do
      payment.update!(amount_input: "15,99")

      expect(payment.reload).to have_attributes(amount_cents: 1_599, next_due_on: Date.new(2026, 12, 5))
    end

    it "cambiar la frecuencia sin ocurrencias pagadas vence en starts_on" do
      payment.update!(frequency: "weekly")

      expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 5))
    end

    it "cambiar la frecuencia recalcula desde la última ocurrencia ya pagada" do
      # Pagada la del 05/12: vence el 05/01 (lo avanzará US-0204)
      payment.update_column(:next_due_on, Date.new(2027, 1, 5))

      payment.update!(frequency: "weekly")
      expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 12))

      payment.update!(starts_on: Date.new(2026, 12, 10), frequency: "monthly")
      expect(payment.reload.next_due_on).to eq(Date.new(2026, 12, 10))
    end

    it "los movimientos ya registrados no cambian" do
      movement = create(:transaction, account: checking, amount_cents: -1_399)

      payment.update!(amount_input: "20", frequency: "yearly")
      expect(movement.reload.amount_cents).to eq(-1_399)
    end
  end

  describe "cuentas y categorías con recurrentes" do
    it "no se borran" do
      payment = build_payment(category_id: subscriptions.id).tap(&:save!)
      transfer = build_payment(flow: "transfer", to_account_id: savings.id, account_id: create(:account, household: household).id).tap(&:save!)

      expect(checking.destroy).to be(false)
      expect(savings.destroy).to be(false)
      expect(subscriptions.destroy).to be(false)
      expect([ payment, transfer ].map { |p| described_class.exists?(p.id) }).to eq([ true, true ])
    end
  end
end
