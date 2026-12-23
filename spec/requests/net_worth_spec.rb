require "rails_helper"

# Resumen del patrimonio (US-0507), en /patrimonio
RSpec.describe "Net worth", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  def page
    Nokogiri::HTML(response.body)
  end

  def text(selector)
    page.at_css(selector)&.text&.squish
  end

  it "sin nada dado de alta, un estado vacío" do
    get net_worth_path

    expect(response.body).to include(I18n.t("net_worth.show.empty_title"), new_account_path)
  end

  it "enseña la cifra, cada clase con su importe y las partidas con su enlace" do
    checking = create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000)
    loan = create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000)
    car = create(:asset, household: household, name: "Coche", loan_account_id: loan.id)

    get net_worth_path

    expect(text("[data-figure='net_worth']")).to eq("9.000,00 €")
    expect(page.css("[data-class] dd").map { |node| node.text.squish }).to eq([ "5.000,00 €", "0,00 €", "12.000,00 €", "−8.000,00 €" ])
    expect(text("[data-breakdown='assets'] li")).to eq("Coche 12.000,00 €")
    expect(text("[data-breakdown='liabilities'] li")).to eq("Préstamo coche −8.000,00 €")
    [ account_path(checking), account_path(loan), net_worth_asset_path(car) ].each do |path|
      expect(page.at_css("[data-breakdown] a[href='#{path}']")).to be_present
    end
    expect(page.at_css("[data-breakdown='investments']")).to be_nil
    expect(page.at_css("[data-excluded]")).to be_nil
  end

  it "la gráfica lleva la línea del neto y las áreas por clase; con menos de dos snapshots, un aviso (US-0509)" do
    create(:account, household: household, opening_balance_cents: 500_000)
    get net_worth_path
    expect(page.at_css("[data-controller='net-worth-chart']")).to be_nil
    expect(text("[data-history-notice]")).to eq(I18n.t("net_worth.history.short"))

    create(:net_worth_snapshot, household: household, date: Date.current - 1, assets_cents: 400_000)
    get net_worth_path
    # Uno de solo totales: la línea, sin áreas, y el aviso
    chart = page.at_css("[data-controller='net-worth-chart']")
    expect(JSON.parse(chart["data-net-worth-chart-net-value"])["data"]).to eq([ 400_000 ])
    expect(JSON.parse(chart["data-net-worth-chart-areas-value"])).to eq([])
    expect(page.at_css("[data-history-notice]")).to be_present

    NetWorthSnapshot.capture!(household, source: "manual")
    get net_worth_path(rango: "12")
    areas = JSON.parse(page.at_css("[data-controller='net-worth-chart']")["data-net-worth-chart-areas-value"])
    expect(areas.map { |area| area["data"] }).to eq([ [ nil, 500_000 ], [ nil, 0 ], [ nil, 0 ], [ nil, 0 ] ])
    expect(text("#evolucion [aria-current='page']")).to eq(I18n.t("net_worth.history.ranges.12"))
    expect(page.at_css("[data-history-notice]")).to be_nil
  end

  it "convierte las cuentas en otra moneda y enseña el importe original (US-0613)" do
    create(:exchange_rate, currency: "USD", date: Date.current - 1, rate: "1.2500")
    create(:account, household: household, name: "Dólares", currency: "USD", opening_balance_cents: 100_000)

    get net_worth_path

    expect(page.css("[data-breakdown='cash'] li").map { |node| node.text.squish }).to include("Dólares 1.000,00 $ 800,00 €")
    expect(page.at_css("[data-excluded]")).to be_nil
  end

  it "avisa de lo que queda fuera y de lo que no tiene precio" do
    create(:account, household: household, name: "Dólares", currency: "USD", opening_balance_cents: 20_000)
    create(:account, household: household, name: "Comunes", opening_balance_cents: 5_000, include_in_net_worth: false)
    create(:trade, holding: create(:holding, household: household))

    get net_worth_path

    excluded = page.css("[data-excluded] li").map { |node| node.text.squish }
    expect(excluded).to contain_exactly("Dólares En USD, sin tipo de cambio 200,00 $", "Comunes Marcado para no contar 50,00 €")
    expect(text("#net-worth-unvalued")).to eq(I18n.t("net_worth.show.unvalued", count: 1))
    expect(text("[data-breakdown='investments']")).to include("Sin precio")
  end
end
