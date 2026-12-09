require "rails_helper"

# Informe mensual (US-0305)
RSpec.describe "Reports", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }

  before do
    travel_to Date.new(2026, 11, 17)
    sign_in_as(user)
  end

  it "/informes lleva al informe del mes en curso" do
    get reports_path
    expect(response).to redirect_to(monthly_report_path("2026-11"))
  end

  it "un mes sin movimientos lo dice" do
    get monthly_report_path("2026-10")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("reports.monthly.show.empty", month: "octubre 2026"))
  end

  it "un mes mal escrito es 404" do
    get "/informes/mensual/noviembre"
    expect(response).to have_http_status(:not_found)
  end

  it "enseña las cifras, el desglose y los avisos del mes" do
    create(:transaction, account: checking, category: salary, amount_cents: 250_000, date: Date.new(2026, 11, 1))
    create(:transaction, account: checking, category: groceries, amount_cents: -30_000, date: Date.new(2026, 11, 3))
    create(:transaction, account: checking, amount_cents: -1_460, adjustment: true, date: Date.new(2026, 11, 4))
    usd = create(:account, household: household, name: "USD", currency: "USD")
    create(:transaction, account: usd, amount_cents: -1_200, date: Date.new(2026, 11, 5))

    get monthly_report_path("2026-11")

    body = CGI.unescapeHTML(response.body)
    expect(body).to include("2.500,00 €", "300,00 €", "2.200,00 €", "88 %", "Supermercado", "Nómina")
    expect(body).to include(I18n.t("reports.adjustments", amount: "−14,60 €"))
    expect(body).to include("USD, ingresos 0,00 $ y gastos 12,00 $")
    expect(body).to include(%(href="#{transactions_path(month: "2026-11", category_id: groceries.id)}"))
  end

  it "no enseña datos de otro hogar" do
    create(:transaction, account: create(:account), amount_cents: -9_999, date: Date.new(2026, 11, 3))

    get monthly_report_path("2026-11")
    expect(response.body).to include(I18n.t("reports.monthly.show.empty", month: "noviembre 2026"))
  end

  it "marca Informes en la navegación" do
    get monthly_report_path("2026-11")
    expect(response.body).to match(%r{<a aria-current="page"[^>]*href="#{reports_path}"})
  end
end
