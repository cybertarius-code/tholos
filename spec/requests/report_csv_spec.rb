require "rails_helper"
require "csv"

# Exportar un informe a CSV (US-0309)
RSpec.describe "Report CSV", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:salary) { create(:category, :income, household: household, name: "Nómina") }
  let(:groceries) { create(:category, household: household, name: "Supermercado", report_group: "essentials") }
  let(:leisure) { create(:category, household: household, name: "Ocio", report_group: "lifestyle") }
  let(:cinema) { create(:category, household: household, name: "Cine", parent: leisure, report_group: nil) }

  before do
    travel_to Date.new(2026, 12, 9)
    sign_in_as(user)
    create(:transaction, account: checking, category: salary, amount_cents: 250_000, date: Date.new(2026, 11, 28))
    create(:transaction, account: checking, category: groceries, amount_cents: -123_456, date: Date.new(2026, 11, 3))
    create(:transaction, account: checking, category: cinema, amount_cents: -1_200, date: Date.new(2026, 11, 4))
    create(:transaction, account: checking, category: leisure, amount_cents: -800, date: Date.new(2026, 11, 5))
    create(:transaction, account: checking, amount_cents: -1_460, adjustment: true, date: Date.new(2026, 11, 6))
    create(:transaction, account: checking, category: groceries, amount_cents: -5_000, date: Date.new(2026, 12, 2))
  end

  def parse(body)
    expect(body).to start_with("﻿")
    CSV.parse(body.delete_prefix("﻿"), col_sep: ";")
  end

  it "el mensual: UTF-8 con BOM, resumen y una fila por hoja con su padre" do
    get monthly_report_path("2026-11", format: :csv)

    expect(response.media_type).to eq("text/csv")
    expect(response.headers["Content-Disposition"]).to include("attachment", "tholos-informe-2026-11.csv")
    rows = parse(response.body.force_encoding("UTF-8"))
    expect(rows[0]).to eq([ "Informe", "noviembre 2026" ])
    expect(rows).to include([ "Ingresos", "2500,00" ], [ "Gastos", "1254,56" ], [ "Balance", "1245,44" ],
                            [ "Ajustes", "-14,60" ], [ "Tasa de ahorro (%)", "49,8" ])
    expect(rows).to include([ "Gasto", "Esenciales", "Supermercado", nil, "1234,56", "98,4" ],
                            [ "Gasto", "Estilo de vida", "Ocio", "Cine", "12,00", "1,0" ],
                            [ "Gasto", "Estilo de vida", "Ocio", "Ocio (general)", "8,00", "0,6" ],
                            [ "Ingreso", nil, "Nómina", nil, "2500,00", "100,0" ])
    expense_rows = rows.select { |row| row[0] == "Gasto" }
    expect(expense_rows.sum { |row| row[4].tr(",", ".").to_d }).to eq(BigDecimal("1254.56"))
  end

  it "el anual: totales por mes y por categoría" do
    get yearly_report_path(2026, format: :csv)

    expect(response.headers["Content-Disposition"]).to include("tholos-informe-2026.csv")
    rows = parse(response.body.force_encoding("UTF-8"))
    expect(rows).to include([ "Mes", "Ingresos", "Gastos", "Balance", "Balance acumulado" ],
                            [ "2026-11", "2500,00", "1254,56", "1245,44", "1245,44" ],
                            [ "2026-12", "0,00", "50,00", "-50,00", "1195,44" ])
    expect(rows.count { |row| row[0]&.match?(/\A2026-\d\d\z/) }).to eq(12)
    expect(rows).to include([ "Gasto", "Esenciales", "Supermercado", nil, "1284,56", "98,5" ])
  end

  it "lleva los importes convertidos, como la página, y dice cuánto incluye y cuánto queda fuera (US-0612)" do
    create(:exchange_rate, currency: "USD", date: Date.new(2026, 11, 10), rate: "1.0690")
    usd = create(:account, household: household, name: "USD", currency: "USD")
    create(:transaction, account: usd, category: salary, amount_cents: 200_000, date: Date.new(2026, 11, 15))
    create(:transaction, account: usd, category: groceries, amount_cents: -900, date: Date.new(2026, 11, 2))

    get monthly_report_path("2026-11", format: :csv)

    rows = parse(response.body.force_encoding("UTF-8"))
    expect(rows).to include([ "Ingresos", "4370,91" ], [ "Gastos", "1254,56" ],
                            [ "Incluido y convertido (USD)", "ingresos 2000,00; gastos 0,00" ],
                            [ "Fuera del informe, sin tipo de cambio (USD)", "ingresos 0,00; gastos 9,00" ])
  end

  it "solo lleva datos del hogar" do
    other = create(:account, name: "Ajena")
    create(:transaction, account: other, amount_cents: -999_999, date: Date.new(2026, 11, 3), payee: "Ajeno")

    get monthly_report_path("2026-11", format: :csv)
    expect(response.body).not_to include("9999,99")
    expect(response.body).to include("1254,56")
  end

  it "el botón de exportar está en las dos pestañas" do
    get monthly_report_path("2026-11")
    expect(response.body).to include(%(href="#{monthly_report_path("2026-11", format: :csv)}"))
    get yearly_report_path(2026)
    expect(response.body).to include(%(href="#{yearly_report_path(2026, format: :csv)}"))
  end
end
