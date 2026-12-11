require "rails_helper"

# Operaciones de compra y venta (US-0502)
RSpec.describe "Trades", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:broker) { create(:account, household: household, name: "Broker", kind: "investment", opening_balance_cents: 200_000) }
  let!(:vwce) { create(:security, household: household, name: "Vanguard FTSE All-World", symbol: "VWCE") }

  before { sign_in_as(user) }

  def buy(quantity: "10", amount: "950", fee: "1", date: "2026-12-01")
    post trades_path, params: { trade: { account_id: broker.id, security_id: vwce.id, kind: "buy", date: date,
                                         quantity_input: quantity, amount_input: amount, fee_input: fee } }
  end

  it "sin cuenta de inversión, ofrece crearla" do
    broker.update!(kind: "checking")
    get new_trade_path

    expect(response.body).to include(I18n.t("trades.new.no_accounts_title"), new_account_path(kind: "investment"))
  end

  it "registra una compra, abre la posición y la ficha muestra sus cifras" do
    buy

    holding = Holding.last
    expect(response).to redirect_to(holding_path(holding))
    follow_redirect!
    expect(response.body).to include(I18n.t("trades.create.success.buy"), "Vanguard FTSE All-World (VWCE)",
                                     "95,10 €", "951,00 €", "10 × 95,00 €", "comisión 1,00 €")
    expect(broker.balance_cents).to eq(200_000 - 95_100)
  end

  it "vender de más vuelve al formulario con el error" do
    buy
    post trades_path, params: { trade: { account_id: broker.id, security_id: vwce.id, kind: "sell", date: "2026-12-02",
                                         quantity_input: "11", amount_input: "1100" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("supera lo que tienes")
  end

  it "sin importe ni cantidad válida vuelve al formulario con los errores" do
    post trades_path, params: { trade: { account_id: broker.id, security_id: vwce.id, kind: "buy", date: "2026-12-02",
                                         quantity_input: "abc", amount_input: "", fee_input: "-1" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("no puede estar en blanco", "no es un número")
  end

  it "edita y borra una operación desde su ficha; el movimiento de efectivo la sigue" do
    buy
    trade = Trade.last
    patch trade_path(trade), params: { trade: { quantity_input: "10", amount_input: "900", fee_input: "" } }
    expect(response).to redirect_to(holding_path(trade.holding_id))
    expect(Transaction.find(trade.transaction_id).amount_cents).to eq(-90_000)

    delete trade_path(trade)
    expect(response).to redirect_to(account_path(broker))
    expect(Trade.count).to eq(0)
    expect(Transaction.where(trade: true).count).to eq(0)
  end

  it "el movimiento de efectivo se edita desde la operación y no se duplica" do
    buy
    movement = Transaction.find(Trade.last.transaction_id)

    get edit_transaction_path(movement)
    expect(response).to redirect_to(edit_trade_path(Trade.last))
    delete transaction_path(movement)
    expect(response).to redirect_to(edit_trade_path(Trade.last))
    expect(Transaction.exists?(movement.id)).to be(true)
    get new_transaction_duplicate_path(movement)
    expect(response).to have_http_status(:not_found)
  end

  it "la cuenta de inversión lista sus posiciones y ofrece registrar operaciones" do
    buy
    get account_path(broker)

    expect(response.body).to include(I18n.t("accounts.show.holdings"), holding_path(Holding.last),
                                     new_trade_path(account_id: broker.id), "Compra de VWCE")
    get transactions_path(month: "2026-12")
    expect(response.body).to include("Compra de VWCE", I18n.t("transactions.index.trade"))
  end

  it "el efectivo de las operaciones no cuenta en informes ni presupuestos" do
    buy(date: Date.current.iso8601)
    get monthly_report_path(Date.current.strftime("%Y-%m"))

    expect(response.body).not_to include("951,00")
  end

  it "no da acceso a operaciones ni posiciones de otro hogar" do
    other = create(:trade)

    get edit_trade_path(other)
    expect(response).to have_http_status(:not_found)
    get holding_path(other.holding_id)
    expect(response).to have_http_status(:not_found)
    post trades_path, params: { trade: { account_id: other.holding.account_id, security_id: other.holding.security_id,
                                         kind: "buy", date: "2026-12-01", quantity_input: "1", amount_input: "1" } }
    expect(response).to have_http_status(:unprocessable_content)
  end
end
