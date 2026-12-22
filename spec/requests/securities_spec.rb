require "rails_helper"

# Catálogo de valores (US-0501), en /patrimonio/valores
RSpec.describe "Securities", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  it "sin valores, un estado vacío que ofrece crear el primero" do
    get securities_path

    expect(response.body).to include(I18n.t("securities.index.empty_title"), new_security_path)
  end

  it "crea un valor y lo lista con su tipo, símbolo, ISIN y moneda" do
    post securities_path, params: { security: {
      name: "Vanguard FTSE All-World", symbol: "VWCE", isin: "IE00BK5BQT80", kind: "etf", sector: "Global", currency: "EUR"
    } }

    expect(response).to redirect_to(security_path(Security.last))
    follow_redirect!
    expect(response.body).to include(I18n.t("securities.create.success"), "Vanguard FTSE All-World (VWCE)")
    get securities_path
    expect(response.body).to include("Vanguard FTSE All-World", "ETF", "VWCE · IE00BK5BQT80 · Global", "EUR")
  end

  it "un símbolo repetido vuelve al formulario con el error" do
    create(:security, household: household, symbol: "VWCE")
    post securities_path, params: { security: { name: "Otro", symbol: "VWCE", kind: "etf", currency: "EUR" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include(I18n.t("activerecord.errors.models.security.attributes.symbol.taken"))
  end

  it "edita y borra un valor" do
    security = create(:security, household: household, name: "Fondo")
    patch security_path(security), params: { security: { name: "Fondo indexado", kind: "index_fund" } }
    expect(response).to redirect_to(security_path(security))
    expect(security.reload).to have_attributes(name: "Fondo indexado", kind: "index_fund")

    delete security_path(security)
    expect(response).to redirect_to(securities_path)
    expect(Security.exists?(security.id)).to be(false)
  end

  it "no da acceso a los valores de otro hogar" do
    other = create(:security)

    get edit_security_path(other)
    expect(response).to have_http_status(:not_found)
    delete security_path(other)
    expect(response).to have_http_status(:not_found)
    expect(Security.exists?(other.id)).to be(true)
  end

  it "Patrimonio enlaza el catálogo en sus pestañas" do
    get holdings_path

    expect(response.body).to include(securities_path)
  end
end
