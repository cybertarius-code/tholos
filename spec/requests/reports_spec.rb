require "rails_helper"

# Informes mensual (US-0305) y anual (US-0306)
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

  it "enseña cuánto incluye convertido (US-0612)" do
    create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 10), rate: "1.0690")
    usd = create(:account, household: household, name: "USD", currency: "USD")
    create(:transaction, account: usd, category: salary, amount_cents: 200_000, date: Date.new(2026, 11, 15))

    get monthly_report_path("2026-11")

    body = CGI.unescapeHTML(response.body)
    expect(body).to include("1.870,91 €", "convertidos a EUR con el tipo del BCE de cada día: USD, ingresos 2.000,00 $ y gastos 0,00 $")
    expect(body).not_to include("Fuera del informe")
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

  describe "informe anual (US-0306)" do
    it "enseña los totales, los 12 meses y las pestañas" do
      create(:transaction, account: checking, category: salary, amount_cents: 250_000, date: Date.new(2026, 11, 28))
      create(:transaction, account: checking, category: groceries, amount_cents: -30_000, date: Date.new(2026, 12, 3))

      get yearly_report_path(2026)

      expect(response).to have_http_status(:ok)
      body = CGI.unescapeHTML(response.body)
      expect(body).to include("2.500,00 €", "300,00 €", "2.200,00 €", "Supermercado")
      expect(body.scan(%r{href="/informes/mensual/2026-\d\d"}).uniq.size).to eq(12)
      expect(body).to include(%(href="#{monthly_report_path("2026-11")}"))
      expect(body).to match(%r{<a aria-current="page"[^>]*>#{I18n.t("reports.tabs.yearly")}</a>})
    end

    it "un año sin movimientos lo dice" do
      get yearly_report_path(2025)
      expect(response.body).to include(I18n.t("reports.yearly.show.empty", year: 2025))
    end

    it "un año mal escrito es 404" do
      get "/informes/anual/dosmil"
      expect(response).to have_http_status(:not_found)
    end

    it "desde el mes, la pestaña Año lleva a su año" do
      get monthly_report_path("2025-03")
      expect(response.body).to include(%(href="#{yearly_report_path(2025)}"))
    end
  end
end
