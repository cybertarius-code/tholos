require "rails_helper"

# Coste mensual y anual de los recurrentes (US-0206)
RSpec.describe RecurringPayments::Summary do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:streaming) { create(:category, household: household, name: "Streaming", parent: leisure) }
  let(:home) { create(:category, household: household, name: "Hogar") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }

  before { travel_to Date.new(2026, 12, 4) }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                           frequency: "monthly", starts_on: Date.new(2026, 12, 10) }.merge(attributes))
  end

  describe "RecurringPayment#monthly_amount" do
    {
      "weekly" => Rational(1_000 * 52, 12),
      "biweekly" => Rational(1_000 * 26, 12),
      "monthly" => Rational(1_000),
      "quarterly" => Rational(1_000, 3),
      "yearly" => Rational(1_000, 12)
    }.each do |frequency, expected|
      it "#{frequency}: 10 € son #{expected.to_f.round(4)} céntimos al mes, sin redondear" do
        expect(create_payment(amount_input: "10", frequency: frequency).monthly_amount).to eq(expected)
      end
    end
  end

  it "el ejemplo de la historia: 58,32 € al mes y 699,88 € al año, redondeando al final" do
    create_payment(name: "Netflix", amount_input: "13,99", frequency: "monthly")
    create_payment(name: "Dominio", amount_input: "12", frequency: "yearly")
    create_payment(name: "Gimnasio", amount_input: "10", frequency: "weekly")

    expect(described_class.new(household).totals.sole).to have_attributes(currency: "EUR", monthly_cents: 5_832,
                                                                          yearly_cents: 69_988, count: 3)
  end

  it "no suman la nómina, las transferencias ni los pagos pausados o cancelados" do
    create_payment(name: "Netflix")
    create_payment(name: "Nómina", flow: "income", amount_input: "2500", category_id: salary.id)
    create_payment(name: "Ahorro", flow: "transfer", to_account_id: savings.id, amount_input: "300")
    create_payment(name: "HBO", amount_input: "9").update_column(:status, "paused")
    create_payment(name: "Disney", amount_input: "9").update_column(:status, "cancelled")

    expect(described_class.new(household).totals.sole.monthly_cents).to eq(1_399)
  end

  it "agrupa por categoría raíz (las hijas suman en el padre) y por prioridad" do
    create_payment(name: "Netflix", category_id: streaming.id, priority: "replaceable")
    create_payment(name: "Cine", amount_input: "20", category_id: leisure.id, priority: "cancel_soon")
    create_payment(name: "Luz", amount_input: "60", category_id: home.id, priority: "essential")
    create_payment(name: "Varios", amount_input: "5")

    summary = described_class.new(household)
    expect(summary.by_category.map { |row| [ row.key&.name, row.monthly_cents ] })
      .to eq([ [ "Hogar", 6_000 ], [ "Ocio", 3_399 ], [ nil, 500 ] ])
    expect(summary.by_priority.map { |row| [ row.key, row.monthly_cents ] })
      .to eq([ [ "essential", 6_000 ], [ "replaceable", 1_399 ], [ "cancel_soon", 2_000 ], [ nil, 500 ] ])
    expect(summary.to_review.map(&:name)).to eq([ "Cine" ])
  end

  it "un total por moneda, sin convertir" do
    usd = create(:account, household: household, name: "USD", currency: "USD")
    create_payment(name: "Netflix")
    create_payment(name: "GitHub", account_id: usd.id, amount_input: "4")

    expect(described_class.new(household).totals.map { |row| [ row.currency, row.monthly_cents ] })
      .to contain_exactly([ "EUR", 1_399 ], [ "USD", 400 ])
  end
end
