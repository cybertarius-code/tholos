require "rails_helper"

# Sugerir una regla al decidir a mano (US-0605)
RSpec.describe "Rule suggestions", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let(:account) { create(:account, household: household, name: "Corriente", opening_date: Date.new(2026, 1, 1)) }
  let!(:health) { create(:category, household: household, name: "Salud propia") }
  let!(:leisure) { create(:category, household: household, name: "Ocio propio") }
  let(:concept) { "COMPRA TARJ. 1234XXXXXXXX5678 FARMACIA SOL" }
  let(:import) do
    stage_statement(account, [ [ "10/02/2026", concept, "-5.00" ], [ "11/02/2026", concept, "-6.00" ],
                               [ "12/02/2026", concept, "-7.00" ], [ "13/02/2026", "OTRA COSA", "-8.00" ] ])
  end
  let(:rows) { import_rows(import) }

  before { sign_in_as(user) }

  def decide(row, **attributes)
    patch import_row_path(row), params: { import_row: attributes }
  end

  def suggestion
    Nokogiri::HTML(response.body).at_css("a[href*='#{new_categorization_rule_path}']")
  end

  it "al decidir una fila ofrece la regla, ya rellena" do
    decide(rows.first, decision: health.id)

    expect(suggestion.text).to eq("Crear regla: contiene «FARMACIA SOL» → Salud propia")
    expect(suggestion["data-turbo-frame"]).to eq("modal")
    get suggestion["href"], headers: { "Turbo-Frame" => "modal" }
    form = Nokogiri::HTML(response.body)
    expect(form.at_css("[name='categorization_rule[pattern]']")["value"]).to eq("FARMACIA SOL")
    expect(form.at_css("[name='categorization_rule[target]'] option[selected]")["value"]).to eq(health.id.to_s)
    expect(form.at_css("[name='import_id']")["value"]).to eq(import.id.to_s)
  end

  it "si se corrige el concepto a la vez, el patrón sale del original y el beneficiario del corregido" do
    decide(rows.first, decision: health.id, concept: "Farmacia Sol")

    query = Rack::Utils.parse_nested_query(URI(suggestion["href"]).query)
    expect(query["categorization_rule"]).to eq("pattern" => "FARMACIA SOL", "target" => health.id.to_s, "payee" => "Farmacia Sol")
  end

  it "también para una transferencia de la misma moneda, y no entre monedas" do
    savings = create(:account, household: household, name: "Ahorro")
    dollars = create(:account, household: household, name: "Dólares", currency: "USD")

    decide(rows.first, decision: "transfer:#{savings.id}")
    expect(suggestion.text).to include("Transferencia con Ahorro")
    decide(rows.second, decision: "transfer:#{dollars.id}", counter_amount_input: "6")
    expect(response).to have_http_status(:ok)
    expect(suggestion).to be_nil
  end

  it "no ofrece nada si ya hay regla, si se omite, si no cambia la decisión o si hay errores" do
    decide(rows.first, decision: "skip")
    expect(suggestion).to be_nil
    decide(rows.second, decision: health.id, amount_input: "nada")
    expect(suggestion).to be_nil
    decide(rows.second, decision: health.id)
    expect(suggestion).to be_present
    decide(rows.second, decision: health.id)
    expect(suggestion).to be_nil

    create(:categorization_rule, household: household, category: leisure, pattern: "FARMACIA")
    decide(rows.third, decision: health.id)
    expect(suggestion).to be_nil
  end

  it "al crearla se aplica a las filas sin decidir del extracto, y no pisa ninguna decisión" do
    decided, own, open, other = rows
    decided.update!(decision: health.id.to_s)
    own.update!(decision: leisure.id.to_s)

    post categorization_rules_path, headers: { "Turbo-Frame" => "modal", "Accept" => "text/vnd.turbo-stream.html, text/html" },
      params: { import_id: import.id, categorization_rule: { pattern: "FARMACIA SOL", match: "contains", target: health.id, enabled: "1" } }

    expect(response.body).to include("Se ha aplicado a 1 fila más", %(target="import_row_#{open.id}"), %(target="import_summary"))
    expect(response.body).not_to include(%(target="import_row_#{own.id}"))
    expect(open.reload).to have_attributes(proposal: "rule", category_id: health.id)
    expect(own.reload).to have_attributes(proposal: "none", category_id: leisure.id)
    expect(decided.reload).to be_proposal_none
    expect(other.reload).to be_undecided
  end

  it "sin modal vuelve al extracto; con errores conserva la importación" do
    post categorization_rules_path, params: { import_id: import.id, categorization_rule: { pattern: "", target: health.id } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(Nokogiri::HTML(response.body).at_css("[name='import_id']")["value"]).to eq(import.id.to_s)

    post categorization_rules_path, params: { import_id: import.id, categorization_rule: { pattern: "FARMACIA", target: health.id, enabled: "1" } }
    expect(response).to redirect_to(account_import_path(account, import))
  end

  it "no se puede aplicar a un extracto de otro hogar" do
    foreign = stage_statement(create(:account), [ [ "10/02/2026", concept, "-5.00" ] ])

    post categorization_rules_path, params: { import_id: foreign.id, categorization_rule: { pattern: "FARMACIA", target: health.id } }

    expect(response).to have_http_status(:not_found)
    expect(CategorizationRule.count).to eq(0)
  end
end
