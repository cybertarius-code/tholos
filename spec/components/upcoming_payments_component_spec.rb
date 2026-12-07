require "rails_helper"

RSpec.describe UpcomingPaymentsComponent, type: :component do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let(:today) { Date.new(2026, 12, 4) }

  before { travel_to today }

  def create_payment(**attributes)
    household.recurring_payments.create!({ name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                           frequency: "monthly", starts_on: today + 3 }.merge(attributes))
  end

  def render_card(days: 7)
    render_inline(described_class.new(upcoming: RecurringPayments::Upcoming.new(household, to: today + days), days: days))
  end

  it "muestra nombre, cuándo vence e importe, dentro de su Turbo Frame" do
    create_payment

    render_card
    expect(page).to have_css("turbo-frame#upcoming_payments[target=_top]")
    expect(page).to have_content("Netflix")
    expect(page).to have_content("vence en 3 días")
    expect(page).to have_content("−13,99 €")
  end

  it "marca el periodo elegido y cambia de periodo dentro del marco" do
    render_card(days: 30)

    expect(page).to have_link("30 días", href: "/dashboard?dias=30") { |link| link["aria-current"] == "page" }
    expect(page).to have_css("a[href='/dashboard?dias=7'][data-turbo-frame=upcoming_payments]")
  end

  it "las transferencias muestran las cuentas en lugar de la categoría" do
    create_payment(name: "Ahorro mensual", flow: "transfer", to_account_id: savings.id, amount_input: "300")

    render_card
    expect(page).to have_content("Corriente → Ahorro")
    expect(page).to have_content(I18n.t("recurring_payments.upcoming.totals.transfers"))
  end

  it "marca los vencidos y ofrece registrar el pago del movimiento programado" do
    payment = create_payment(name: "Luz", starts_on: today - 2)
    payment.generate_scheduled!
    movement = Transaction.find_by!(recurring_payment_id: payment.id)

    render_card
    expect(page).to have_content(I18n.t("recurring_payments.upcoming.overdue"))
    expect(page).to have_content("vencido hace 2 días")
    expect(page).to have_css("a[href='/movimientos/#{movement.id}/pago/registrar'][data-turbo-frame=modal]")
  end

  it "sin movimiento generado ofrece generar y registrar solo la próxima ocurrencia" do
    payment = create_payment(name: "Clase", frequency: "weekly", starts_on: today + 10)

    render_card(days: 30)
    expect(page).to have_css("a[href='/recurrentes/#{payment.id}/pago/registrar']", count: 1)
  end

  it "sin vencimientos enseña el estado vacío" do
    render_card
    expect(page).to have_content(I18n.t("recurring_payments.upcoming.empty", count: 7))
    expect(page).to have_link(I18n.t("recurring_payments.index.new"))
  end

  it "avisa del fin de un periodo de prueba (US-0208)" do
    create_payment(name: "Disney+", priority: "trial", trial_ends_on: today + 3)
    create_payment(name: "Max", priority: "trial", trial_ends_on: today)

    render_card
    expect(page).to have_css("[role=status]", text: "La prueba de Disney+ acaba en 3 días")
    expect(page).to have_css("[role=status]", text: "La prueba de Max acaba hoy")
  end
end
