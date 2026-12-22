require "rails_helper"

# Valoraciones de un bien (US-0506)
RSpec.describe "Asset valuations", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:flat) { create(:asset, household: household, name: "Piso", category: "property", purchase_price_cents: 20_000_000) }

  before { sign_in_as(user) }

  def value
    Nokogiri::HTML(response.body).at_css("[data-figure='value']").text.squish
  end

  it "registra una valoración y pasa a ser el valor actual, en la ficha y en la galería" do
    post net_worth_asset_valuations_path(flat), params: { valuation: { date: "2026-12-01", value_input: "230.000" } }

    expect(response).to redirect_to(net_worth_asset_path(flat))
    follow_redirect!
    expect(value).to eq("230.000,00 €")
    expect(response.body).to include(I18n.t("assets.valuations.create.success"), "valorado el 1 dic 2026")
    get net_worth_assets_path
    expect(value).to eq("230.000,00 €")
  end

  it "otra del mismo día la corrige, no la duplica" do
    create(:valuation, asset: flat, date: Date.new(2026, 12, 1), value_cents: 1)
    post net_worth_asset_valuations_path(flat), params: { valuation: { date: "2026-12-01", value_input: "225000,50" } }

    expect(Valuation.where(asset_id: flat.id).pluck(:date, :value_cents)).to eq([ [ Date.new(2026, 12, 1), 22_500_050 ] ])
  end

  it "una no válida vuelve a la ficha con el error y sin perder el valor actual" do
    create(:valuation, asset: flat, date: Date.new(2026, 12, 1), value_cents: 23_000_000)
    post net_worth_asset_valuations_path(flat), params: { valuation: { date: "2026-12-01", value_input: "" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco")
    expect(value).to eq("230.000,00 €")
  end

  it "con dos o más, la gráfica con su resumen y el histórico; se pueden borrar" do
    create(:valuation, asset: flat, date: Date.new(2026, 6, 1), value_cents: 21_000_000)
    last = create(:valuation, asset: flat, date: Date.new(2026, 12, 1), value_cents: 23_000_000)
    get net_worth_asset_path(flat)
    expect(response.body).to include('data-controller="balance-chart"', "de 210.000,00 € a 230.000,00 €",
                                     I18n.t("assets.valuations.history", count: 2))

    delete net_worth_asset_valuation_path(flat, last)
    follow_redirect!
    expect(value).to eq("210.000,00 €")
  end

  it "la galería hace las mismas consultas con 1 bien que con 5" do
    count_queries = lambda do
      queries = 0
      callback = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get net_worth_assets_path }
      queries
    end
    add = lambda do
      loan = create(:account, household: household, kind: "loan", opening_balance_cents: -100)
      create(:valuation, asset: create(:asset, household: household, loan_account_id: loan.id))
    end
    add.call
    get net_worth_assets_path
    one = count_queries.call
    4.times { add.call }

    expect(count_queries.call).to eq(one)
  end

  it "no da acceso a los bienes ni a las valoraciones de otro hogar" do
    other = create(:valuation)

    post net_worth_asset_valuations_path(other.asset), params: { valuation: { date: "2026-12-02", value_input: "1" } }
    expect(response).to have_http_status(:not_found)
    delete net_worth_asset_valuation_path(flat, other)
    expect(response).to have_http_status(:not_found)
  end
end
