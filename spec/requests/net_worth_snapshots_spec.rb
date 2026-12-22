require "rails_helper"

# Snapshots del patrimonio (US-0508)
RSpec.describe "Net worth snapshots", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:today) { Date.new(2026, 12, 22) }
  let!(:checking) { create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000) }

  before do
    travel_to today
    sign_in_as(user)
  end

  def text(selector)
    Nokogiri::HTML(response.body).at_css(selector)&.text&.squish
  end

  it "'Registrar patrimonio' guarda el de hoy con su desglose; repetirlo lo sustituye" do
    2.times { post net_worth_capture_path }

    snapshot = NetWorthSnapshot.find_by!(household_id: household.id)
    expect(snapshot).to have_attributes(date: today, source: "manual")
    follow_redirect!
    expect(response.body).to include(I18n.t("net_worth.captures.create.success"), "Patrimonio del 22 dic 2026")
    expect(text("[data-breakdown='cash'] li")).to eq("Corriente 5.000,00 €")
  end

  it "el resumen enseña la variación frente al último anterior a hoy, o nada si no hay" do
    post net_worth_capture_path
    get net_worth_path
    expect(text("[data-figure='variation']")).to be_nil

    create(:net_worth_snapshot, household: household, date: Date.new(2026, 10, 31), assets_cents: 1)
    create(:net_worth_snapshot, household: household, date: Date.new(2026, 11, 30), assets_cents: 400_000)
    get net_worth_path
    expect(text("[data-figure='variation']")).to eq("+1.000,00 € (+25,0 %) desde el 30 nov 2026")
  end

  it "la variación a la baja va en negativo y, desde un patrimonio negativo, sin porcentaje" do
    snapshot = create(:net_worth_snapshot, household: household, date: Date.new(2026, 11, 30), assets_cents: 1_000_000)
    get net_worth_path
    expect(text("[data-figure='variation']")).to eq("−5.000,00 € (−50,0 %) desde el 30 nov 2026")

    snapshot.update!(assets_cents: 0, liabilities_cents: 100_000)
    get net_worth_path
    expect(text("[data-figure='variation']")).to eq("+6.000,00 € desde el 30 nov 2026")
  end

  it "añade un mes pasado con solo los totales y lo borra" do
    get new_net_worth_snapshot_path
    expect(response.body).to include('value="2026-11-30"')

    post net_worth_snapshots_path, params: { net_worth_snapshot: { date: "2026-03-31", assets_input: "10.000", liabilities_input: "2.500" } }
    expect(response).to redirect_to(net_worth_snapshots_path)
    follow_redirect!
    snapshot = NetWorthSnapshot.find_by!(household_id: household.id)
    expect(text("#net_worth_snapshot_#{snapshot.id}")).to eq("31 mar 2026 Manual 7.500,00 €")

    get net_worth_snapshot_path(snapshot)
    expect(response.body).to include(I18n.t("net_worth.snapshots.show.totals_only"))
    expect(response.body).not_to include(net_worth_snapshot_recalculation_path(snapshot))
    delete net_worth_snapshot_path(snapshot)
    expect(NetWorthSnapshot.exists?(snapshot.id)).to be(false)
  end

  it "un alta no válida, o sobre una fecha con desglose, vuelve al formulario" do
    post net_worth_snapshots_path, params: { net_worth_snapshot: { date: "", assets_input: "x", liabilities_input: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('value="x"')

    post net_worth_capture_path
    post net_worth_snapshots_path, params: { net_worth_snapshot: { date: today.iso8601, assets_input: "1", liabilities_input: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("ya tiene un patrimonio registrado con su desglose")
  end

  it "recalcula uno automático, que no se puede borrar; uno manual no se recalcula" do
    auto = NetWorthSnapshot.capture!(household, source: "auto", on: Date.new(2026, 11, 30))
    create(:transaction, account: checking, amount_cents: -1_000, date: Date.new(2026, 11, 30))

    post net_worth_snapshot_recalculation_path(auto)
    follow_redirect!
    expect(text("[data-figure='net_worth']")).to eq("4.990,00 €")
    delete net_worth_snapshot_path(auto)
    expect(response).to have_http_status(:not_found)

    post net_worth_snapshot_recalculation_path(create(:net_worth_snapshot, household: household, date: Date.new(2026, 10, 31)))
    expect(response).to have_http_status(:not_found)
  end

  it "el desglose guardado se lee aunque la partida ya no exista" do
    asset = create(:asset, household: household, name: "Moto")
    post net_worth_capture_path
    asset.destroy!
    follow_redirect!

    expect(text("[data-breakdown='assets'] li")).to eq("Moto 12.000,00 €")
  end

  it "no da acceso a los de otro hogar" do
    other = create(:net_worth_snapshot, source: "auto")

    get net_worth_snapshot_path(other)
    expect(response).to have_http_status(:not_found)
    post net_worth_snapshot_recalculation_path(other)
    expect(response).to have_http_status(:not_found)
    get net_worth_snapshots_path
    expect(response.body).not_to include(net_worth_snapshot_path(other))
  end
end
