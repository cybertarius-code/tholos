require "rails_helper"

# Precios manuales de un valor (US-0504)
RSpec.describe "Security prices", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:vwce) { create(:security, household: household, name: "Vanguard FTSE All-World", symbol: "VWCE") }

  before { sign_in_as(user) }

  it "sin precios, la ficha lo dice y ofrece registrar uno" do
    get security_path(vwce)

    expect(response.body).to include(I18n.t("securities.show.no_price"), security_prices_path(vwce))
  end

  it "registra un precio y es el precio actual" do
    post security_prices_path(vwce), params: { price: { date: "2026-12-01", price_input: "101" } }

    expect(response).to redirect_to(security_path(vwce))
    follow_redirect!
    expect(response.body).to include(I18n.t("securities.prices.create.success"), "101,00 €", "del 1 dic 2026")
  end

  it "un precio del mismo día corrige el anterior, no lo duplica" do
    create(:price, security: vwce, date: Date.new(2026, 12, 1), price_cents: 10_000)
    post security_prices_path(vwce), params: { price: { date: "2026-12-01", price_input: "102,50" } }

    expect(Price.where(security_id: vwce.id).pluck(:date, :price_cents)).to eq([ [ Date.new(2026, 12, 1), 10_250 ] ])
  end

  it "un precio no válido vuelve a la ficha con el error" do
    post security_prices_path(vwce), params: { price: { date: "2026-12-01", price_input: "" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco")
  end

  it "con dos precios o más, la gráfica con su resumen y el histórico" do
    create(:price, security: vwce, date: Date.new(2026, 11, 1), price_cents: 9_500)
    create(:price, security: vwce, date: Date.new(2026, 12, 1), price_cents: 10_100)
    get security_path(vwce)

    expect(response.body).to include('data-controller="balance-chart"', "de 95,00 € a 101,00 €",
                                     I18n.t("securities.show.history", count: 2))
  end

  it "borra un precio" do
    price = create(:price, security: vwce)
    delete security_price_path(vwce, price)

    expect(response).to redirect_to(security_path(vwce))
    expect(Price.exists?(price.id)).to be(false)
  end

  it "no da acceso a los precios de otro hogar" do
    other = create(:price)

    post security_prices_path(other.security), params: { price: { date: "2026-12-02", price_input: "1" } }
    expect(response).to have_http_status(:not_found)
    delete security_price_path(vwce, other)
    expect(response).to have_http_status(:not_found)
  end

  it "la ficha de la posición enseña el último precio y la gráfica" do
    holding = create(:holding, household: household, security: vwce, account: create(:account, household: household, kind: "investment"))
    create(:trade, holding: holding)
    create(:price, security: vwce, date: Date.new(2026, 11, 1), price_cents: 9_500)
    create(:price, security: vwce, date: Date.new(2026, 12, 1), price_cents: 10_100)
    get holding_path(holding)

    expect(response.body).to include("101,00 € del 1 dic 2026", 'data-controller="balance-chart"', security_path(vwce))
  end
end
