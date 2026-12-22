require "rails_helper"

# Bienes (US-0505), en /patrimonio/bienes
RSpec.describe "Assets", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:loan) { create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000) }

  before { sign_in_as(user) }

  def figure(name, scope: "")
    Nokogiri::HTML(response.body).at_css("#{scope} [data-figure='#{name}']")&.text&.squish
  end

  it "sin bienes, un estado vacío que ofrece dar de alta el primero" do
    get net_worth_assets_path

    expect(response.body).to include(I18n.t("assets.index.empty_title"), new_net_worth_asset_path)
  end

  it "da de alta el coche con su préstamo: la ficha enseña valor, deuda y neto" do
    post net_worth_assets_path, params: { asset: { name: "Coche", category: "vehicle", usage: "personal", purchased_on: "2025-05-01",
                                                   purchase_price_input: "12.000", currency: "EUR", loan_account_id: loan.id, notes: "" } }

    asset = Asset.find_by!(household_id: household.id)
    expect(response).to redirect_to(net_worth_asset_path(asset))
    follow_redirect!
    expect(response.body).to include("Vehículo · Personal", I18n.t("assets.create.success"))
    expect([ figure("value"), figure("loan"), figure("net") ]).to eq([ "12.000,00 €", "−8.000,00 €", "4.000,00 €" ])
  end

  it "la galería enseña valor y neto, y avisa de lo que no tiene valor" do
    car = create(:asset, household: household, name: "Coche", loan_account_id: loan.id)
    bike = create(:asset, household: household, name: "Bici", purchase_price_cents: 80_000)
    ring = create(:asset, household: household, name: "Anillo", category: "jewelry", purchase_price_cents: nil)

    get net_worth_assets_path

    expect(figure("value", scope: "#asset_#{car.id}")).to eq("12.000,00 €")
    expect(figure("net", scope: "#asset_#{car.id}")).to eq("Neto: 4.000,00 € con Préstamo coche")
    expect(figure("value", scope: "#asset_#{bike.id}")).to eq("800,00 €")
    expect(figure("net", scope: "#asset_#{bike.id}")).to be_nil
    expect(figure("value", scope: "#asset_#{ring.id}")).to eq(I18n.t("assets.no_value"))
  end

  it "un alta no válida vuelve al formulario con los errores" do
    post net_worth_assets_path, params: { asset: { name: "", category: "vehicle", currency: "EUR", purchase_price_input: "abc" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco", "no es un número", 'value="abc"')
  end

  it "el formulario solo ofrece préstamos del hogar: abiertos, o el ya vinculado" do
    closed = create(:account, :closed, household: household, name: "Hipoteca vieja", kind: "loan")
    create(:account, household: household, name: "Nómina")
    create(:account, name: "Préstamo ajeno", kind: "loan")
    loan

    get new_net_worth_asset_path
    expect(response.body).to include("Préstamo coche (EUR)")
    expect(response.body).not_to include("Hipoteca vieja", "Nómina", "Préstamo ajeno")

    get edit_net_worth_asset_path(create(:asset, household: household, loan_account_id: closed.id))
    expect(response.body).to include("Hipoteca vieja (EUR)")
  end

  it "edita y borra; al borrar, el préstamo sigue" do
    asset = create(:asset, household: household, loan_account_id: loan.id)

    patch net_worth_asset_path(asset), params: { asset: { name: "Coche nuevo", loan_account_id: "" } }
    expect(response).to redirect_to(net_worth_asset_path(asset))
    expect(asset.reload).to have_attributes(name: "Coche nuevo", loan_account_id: nil)

    patch net_worth_asset_path(asset), params: { asset: { name: "" } }
    expect(response).to have_http_status(:unprocessable_content)

    delete net_worth_asset_path(asset)
    expect(response).to redirect_to(net_worth_assets_path)
    expect(Asset.exists?(asset.id)).to be(false)
    expect(Account.exists?(loan.id)).to be(true)
  end

  it "se excluye del patrimonio con la casilla del formulario (US-0510)" do
    asset = create(:asset, household: household, name: "Coche")
    get edit_net_worth_asset_path(asset)
    expect(Nokogiri::HTML(response.body).at_css("input[type=checkbox][name='asset[include_in_net_worth]']")["checked"]).to be_present

    patch net_worth_asset_path(asset), params: { asset: { include_in_net_worth: "0" } }
    follow_redirect!
    expect(response.body).to include(I18n.t("net_worth.outside"))
    get net_worth_path
    expect(Nokogiri::HTML(response.body).at_css("[data-excluded]").text.squish).to include("Coche Marcado para no contar 12.000,00 €")
  end

  it "no da acceso a los bienes de otro hogar ni acepta su préstamo" do
    other = create(:asset)
    get net_worth_asset_path(other)
    expect(response).to have_http_status(:not_found)
    delete net_worth_asset_path(other)
    expect(response).to have_http_status(:not_found)

    foreign = create(:account, kind: "loan")
    post net_worth_assets_path, params: { asset: { name: "Coche", category: "vehicle", currency: "EUR", loan_account_id: foreign.id } }
    expect(response).to have_http_status(:unprocessable_content)
  end
end
