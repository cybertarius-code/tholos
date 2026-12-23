require "rails_helper"

# Reglas de categorización al importar (US-0604)
RSpec.describe Imports::Propose, "con reglas" do
  let(:checking) { create(:account, name: "Corriente", opening_date: Date.new(2026, 1, 1)) }
  let(:household) { checking.household }
  let(:savings) { create(:account, household: household, name: "Ahorro", opening_date: Date.new(2026, 1, 1)) }
  let(:food) { create(:category, household: household, name: "Alimentación") }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:concept) { "COMPRA TARJ. 1234XXXXXXXX5678 MERCADONA MADRID" }
  let(:rows) { [ [ "10/01/2026", concept, "-20.00" ] ] }

  around { |example| travel_to(Date.new(2026, 1, 31)) { example.run } }

  def rule(**attributes)
    create(:categorization_rule, household: household, **attributes)
  end

  def first_row(import) = import_rows(import).first

  it "propone la categoría y el beneficiario, y el movimiento se guarda con él" do
    mercadona = rule(category: food, payee: "Mercadona")
    import = stage_statement(checking, rows)

    expect(first_row(import)).to have_attributes(proposal: "rule", category_id: food.id, payee: "Mercadona",
                                                 categorization_rule_id: mercadona.id, concept: concept)
    Imports::Commit.call(import)
    expect(Transaction.sole).to have_attributes(category_id: food.id, payee: "Mercadona")
  end

  it "el beneficiario no cambia la huella: reimportar sale duplicado" do
    rule(category: food, payee: "Mercadona")
    Imports::Commit.call(stage_statement(checking, rows))

    expect(first_row(stage_statement(checking, rows))).to have_attributes(proposal: "duplicate", skipped: true, category_id: nil)
  end

  it "propone una transferencia" do
    rule(pattern: "PARA AHORRO", match: "starts_with", category: nil, counter_account: savings)

    expect(first_row(stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO SABADELL", "-300.00" ] ])))
      .to have_attributes(proposal: "rule", counter_account_id: savings.id, category_id: nil)
  end

  it "aplica solo la primera de la lista, y no las desactivadas" do
    rule(category: leisure, enabled: false)
    rule(category: food)
    rule(category: leisure)

    expect(first_row(stage_statement(checking, rows)).category_id).to eq(food.id)
  end

  it "una regla hacia una cuenta de otra moneda deja la fila sin decidir" do
    dollars = create(:account, household: household, currency: "USD")
    rule(category: nil, counter_account: dollars)
    rule(category: food)

    expect(first_row(stage_statement(checking, rows))).to be_undecided
  end

  it "lo ya registrado manda, y con varios candidatos la regla tampoco decide" do
    rule(category: food)
    recorded = create(:transaction, account: checking, amount_cents: -2_000, date: Date.new(2026, 1, 9))
    expect(first_row(stage_statement(checking, rows))).to have_attributes(proposal: "recorded", matched_transaction_id: recorded.id, category_id: nil)

    create(:transaction, account: checking, amount_cents: -2_000, date: Date.new(2026, 1, 10))
    expect(first_row(stage_statement(checking, rows))).to be_undecided
  end

  it "la transferencia con el otro extracto sustituye a lo que propuso una regla" do
    rule(pattern: "PARA AHORRO", category: food, payee: "Hucha")
    out = stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ] ])
    expect(first_row(out)).to be_proposal_rule

    stage_statement(savings, [ [ "10/01/2026", "TRASPASO", "300.00" ] ])

    expect(first_row(out)).to have_attributes(proposal: "transfer", counter_account_id: savings.id, category_id: nil,
                                              payee: nil, categorization_rule_id: nil)
  end

  it "no usa reglas de otro hogar" do
    create(:categorization_rule)

    expect(first_row(stage_statement(checking, rows))).to be_undecided
  end

  it "cambiar la decisión o el concepto quita el beneficiario de la regla" do
    rule(category: food, payee: "Mercadona")
    decided, renamed = import_rows(stage_statement(checking, rows + rows))

    decided.update!(decision: leisure.id.to_s)
    renamed.update!(concept: "Súper del barrio", decision: food.id.to_s)

    expect(decided).to have_attributes(proposal: "none", payee: nil, categorization_rule_id: nil)
    expect(renamed).to have_attributes(proposal: "rule", payee: nil)
  end

  it "borrar la regla no cambia lo que ya propuso" do
    mercadona = rule(category: food, payee: "Mercadona")
    import = stage_statement(checking, rows)
    mercadona.destroy!

    expect(first_row(import)).to have_attributes(proposal: "rule", category_id: food.id, categorization_rule_id: nil)
  end
end
