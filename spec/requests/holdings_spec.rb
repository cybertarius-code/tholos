require "rails_helper"

# Posiciones de inversión (US-0503), en /patrimonio/inversiones
RSpec.describe "Holdings", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:broker) { create(:account, household: household, name: "Broker", kind: "investment") }

  before { sign_in_as(user) }

  def trade!(security, kind, quantity, amount, date: Date.new(2026, 12, 1), account: broker)
    Trade.create!(household: household, account_id: account.id, security_id: security.id, kind: kind, date: date,
                  quantity_input: quantity, amount_input: amount)
  end

  it "sin inversiones, un estado vacío que ofrece registrar la primera operación" do
    get holdings_path

    expect(response.body).to include(I18n.t("holdings.index.empty_title"), new_trade_path)
  end

  it "lista las abiertas con valor, G/P y ROI, los totales por moneda y las cerradas aparte" do
    vwce = create(:security, household: household, name: "Vanguard", symbol: "VWCE")
    btc = create(:security, household: household, name: "Bitcoin", symbol: "BTC")
    aapl = create(:security, household: household, name: "Apple", currency: "USD")
    trade!(vwce, "buy", "10", "950")
    trade!(btc, "buy", "0,5", "20000")
    trade!(btc, "sell", "0,5", "25000", date: Date.new(2026, 12, 2))
    trade!(aapl, "buy", "2", "300", account: create(:account, household: household, kind: "investment", currency: "USD"))
    create(:price, security: vwce, date: Date.new(2026, 12, 1), price_cents: 10_100)

    get holdings_path

    page = Nokogiri::HTML(response.body)
    vwce_row = page.at_css("#holding_#{Holding.find_by!(security_id: vwce.id).id}")
    expect(vwce_row.text.squish).to include("Vanguard (VWCE)", "10 a 95,00 €", "1.010,00 €", "60,00 €", "+6,3 %")
    expect(page.at_css("#holding_#{Holding.find_by!(security_id: aapl.id).id}").text).to include(I18n.t("holdings.index.no_price"))
    expect(page.at_css("[data-currency='EUR']").text.squish).to include("Valor en EUR 1.010,00 €")
    expect(page.at_css("[data-currency='USD']").text).to include(I18n.t("holdings.index.unpriced", count: 1))
    expect(response.body).to include(I18n.t("holdings.index.currencies_note"))
    closed = page.at_css("#holdings-closed").text.squish
    expect(closed).to include("Bitcoin (BTC)", "5.000,00 €")
  end

  it "el detalle de la posición enseña valor de mercado, G/P y ROI" do
    vwce = create(:security, household: household, name: "Vanguard")
    trade!(vwce, "buy", "10", "950")
    create(:price, security: vwce, date: Date.new(2026, 12, 1), price_cents: 10_100)

    get holding_path(Holding.last)

    expect(response.body).to include("1.010,00 €", "+6,3 %", I18n.t("holdings.show.market_value"))
  end

  it "excluye la posición del patrimonio y la vuelve a incluir (US-0510)" do
    trade!(create(:security, household: household, name: "Vanguard"), "buy", "10", "950")
    holding = Holding.last

    patch holding_path(holding), params: { holding: { include_in_net_worth: "false" } }
    follow_redirect!
    expect(holding.reload).not_to be_include_in_net_worth
    expect(response.body).to include(I18n.t("holdings.update.excluded"), I18n.t("net_worth.outside"), I18n.t("holdings.show.include"))

    patch holding_path(holding), params: { holding: { include_in_net_worth: "true" } }
    follow_redirect!
    expect(holding.reload).to be_include_in_net_worth
    expect(response.body).to include(I18n.t("holdings.show.exclude"))
    expect(response.body).not_to include(I18n.t("net_worth.outside"))
  end

  it "no cambia las posiciones de otro hogar" do
    patch holding_path(create(:holding)), params: { holding: { include_in_net_worth: "false" } }
    expect(response).to have_http_status(:not_found)
  end

  it "no lista las posiciones de otro hogar" do
    other = create(:trade)

    get holdings_path
    expect(response.body).not_to include(holding_path(other.holding_id))
  end
end
