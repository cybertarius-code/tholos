require "rails_helper"

# Lo que garantiza la BD aunque se salte el modelo (PRD-F2 §5, ADR-0014 C)
RSpec.describe RecurringPayment, "database integrity" do
  let!(:household) { create(:household) }
  let!(:checking) { create(:account, household: household) }
  let!(:savings) { create(:account, household: household) }
  let!(:category) { create(:category, household: household) }

  def insert(overrides = {})
    # Savepoint: varias violaciones en el mismo ejemplo
    described_class.transaction(requires_new: true) do
      described_class.insert!({ household_id: household.id, account_id: checking.id, flow: "expense", name: "Netflix",
                              amount_cents: 1_399, currency: "EUR", interval_unit: "month", interval_count: 1,
                              starts_on: Date.new(2026, 12, 5), next_due_on: Date.new(2026, 12, 5) }.merge(overrides))
    end
  end

  it "admite una fila correcta" do
    expect { insert }.to change(described_class, :count).by(1)
  end

  it "rechaza una transferencia sin destino y un gasto con destino (transferencia_con_destino)" do
    expect { insert(flow: "transfer") }.to raise_error(ActiveRecord::CheckViolation, /recurring_payments_transferencia_con_destino/)
    expect { insert(to_account_id: savings.id) }.to raise_error(ActiveRecord::CheckViolation, /recurring_payments_transferencia_con_destino/)
  end

  it "rechaza una transferencia con categoría (transferencia_sin_categoria)" do
    expect { insert(flow: "transfer", to_account_id: savings.id, category_id: category.id) }
      .to raise_error(ActiveRecord::CheckViolation, /recurring_payments_transferencia_sin_categoria/)
  end

  it "rechaza la misma cuenta como origen y destino (destino_distinto)" do
    expect { insert(flow: "transfer", to_account_id: checking.id) }
      .to raise_error(ActiveRecord::CheckViolation, /recurring_payments_destino_distinto/)
  end

  it "rechaza factura/suscripción fuera de los gastos (kind_solo_en_gastos)" do
    expect { insert(flow: "income", kind: "bill") }
      .to raise_error(ActiveRecord::CheckViolation, /recurring_payments_kind_solo_en_gastos/)
  end

  it "rechaza importe e intervalo no positivos y valores fuera de lista" do
    expect { insert(amount_cents: 0) }.to raise_error(ActiveRecord::CheckViolation, /importe_positivo/)
    expect { insert(interval_count: 0) }.to raise_error(ActiveRecord::CheckViolation, /intervalo_positivo/)
    expect { insert(flow: "gift") }.to raise_error(ActiveRecord::CheckViolation, /flow_check/)
    expect { insert(interval_unit: "day") }.to raise_error(ActiveRecord::CheckViolation, /interval_unit_check/)
    expect { insert(status: "done") }.to raise_error(ActiveRecord::CheckViolation, /status_check/)
    expect { insert(priority: "meh") }.to raise_error(ActiveRecord::CheckViolation, /priority_check/)
  end

  it "rechaza otra moneda que la de la cuenta y un destino de otra moneda o de otro hogar" do
    dollars = create(:account, household: household, currency: "USD")
    foreign = create(:account)

    expect { insert(currency: "USD") }.to raise_error(ActiveRecord::InvalidForeignKey, /account_currency_fk/)
    expect { insert(flow: "transfer", to_account_id: dollars.id) }
      .to raise_error(ActiveRecord::InvalidForeignKey, /to_account_currency_fk/)
    expect { insert(flow: "transfer", to_account_id: foreign.id) }
      .to raise_error(ActiveRecord::InvalidForeignKey, /to_account_household_fk/)
  end

  it "convierte una violación en error de validación (ConstraintViolationErrors)" do
    payment = create(:recurring_payment, :transfer, household: household, account: checking)
    payment.to_account_id = checking.id
    # Saltando la validación del modelo, el CHECK da un error y no un 500
    allow(payment).to receive(:transfer_is_valid)

    expect(payment.save).to be(false)
    expect(payment.errors.of_kind?(:to_account_id, :same_as_from)).to be(true)
  end

  it "admite una sola ocurrencia por pago y fecha (transactions_una_ocurrencia_por_fecha)" do
    payment_id = insert.rows.first.first
    row = { household_id: household.id, account_id: checking.id, amount_cents: -1_399, currency: "EUR",
            date: Date.new(2026, 12, 5), status: "scheduled", recurring_payment_id: payment_id,
            created_at: Time.current, updated_at: Time.current }
    Transaction.insert!(row)

    expect { Transaction.transaction(requires_new: true) { Transaction.insert!(row) } }
      .to raise_error(ActiveRecord::RecordNotUnique, /transactions_una_ocurrencia_por_fecha/)
    expect { Transaction.insert!(row.merge(recurring_payment_id: nil)) }.not_to raise_error
  end
end
