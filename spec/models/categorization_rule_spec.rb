require "rails_helper"

# Reglas de categorización (US-0604)
RSpec.describe CategorizationRule do
  let(:household) { create(:household) }
  let(:account) { create(:account, household: household, name: "Corriente") }
  let(:savings) { create(:account, household: household, name: "Ahorro") }
  let(:food) { create(:category, household: household, name: "Alimentación") }

  def rule(**attributes)
    build(:categorization_rule, household: household, category: food, **attributes)
  end

  def matches?(rule, concept, amount_cents: -1_000, account_id: account.id)
    rule.matches?(concept: concept, amount_cents: amount_cents, account_id: account_id)
  end

  describe "comparación" do
    it "ignora mayúsculas, tildes y espacios repetidos, en los dos lados" do
      expect(matches?(rule(pattern: "panadería  el trigo"), "COMPRA PANADERIA EL   TRIGO")).to be(true)
      expect(matches?(rule(pattern: "PANADERIA"), "Panadería")).to be(true)
      expect(matches?(rule(pattern: "MERCADONA"), "CARREFOUR")).to be(false)
    end

    it "empieza por" do
      starts = rule(pattern: "para ahorro", match: "starts_with")

      expect(matches?(starts, "PARA AHORRO SABADELL")).to be(true)
      expect(matches?(starts, "TRASPASO PARA AHORRO")).to be(false)
    end

    it "el patrón es literal: %, _, * y . no son comodines" do
      expect(matches?(rule(pattern: "50%"), "DESCUENTO 50% HOY")).to be(true)
      expect(matches?(rule(pattern: "%"), "MERCADONA")).to be(false)
      expect(matches?(rule(pattern: "A_B"), "AXB")).to be(false)
      expect(matches?(rule(pattern: "A.*B"), "AXXB")).to be(false)
      expect(matches?(rule(pattern: "(S.A.)"), "LUZ (S.A.)")).to be(true)
    end

    it "combina cuenta, entrada o salida e importe, con los límites incluidos" do
      combined = rule(pattern: "BIZUM", account_id: account.id, direction: "out", min_input: "10", max_input: "20,50")

      expect(matches?(combined, "BIZUM", amount_cents: -1_000)).to be(true)
      expect(matches?(combined, "BIZUM", amount_cents: -2_050)).to be(true)
      expect(matches?(combined, "BIZUM", amount_cents: -999)).to be(false)
      expect(matches?(combined, "BIZUM", amount_cents: -2_051)).to be(false)
      expect(matches?(combined, "BIZUM", amount_cents: 1_500)).to be(false)
      expect(matches?(combined, "BIZUM", amount_cents: -1_500, account_id: savings.id)).to be(false)
    end

    it "una transferencia no se aplica a la cuenta de la que es destino" do
      transfer = build(:categorization_rule, household: household, category: nil, counter_account: savings)

      expect(matches?(transfer, "MERCADONA")).to be(true)
      expect(matches?(transfer, "MERCADONA", account_id: savings.id)).to be(false)
    end
  end

  describe "validaciones" do
    it "lleva una categoría o una cuenta, nunca las dos ni ninguna" do
      expect(rule(target: "").tap(&:valid?).errors).to be_added(:target, :blank)
      expect(rule(target: "transfer:#{savings.id}")).to have_attributes(valid?: true, category_id: nil, counter_account_id: savings.id)
      both = rule.tap(&:save!)
      expect { both.update_columns(counter_account_id: savings.id) }.to raise_error(ActiveRecord::CheckViolation, /un_destino/)
    end

    it "no admite categorías ni cuentas de otro hogar, archivadas o cerradas" do
      expect(rule(category: create(:category))).not_to be_valid
      expect(rule(target: "transfer:#{create(:account).id}")).not_to be_valid
      expect(rule(account_id: create(:account).id)).not_to be_valid
      expect(rule(category: create(:category, :archived, household: household))).not_to be_valid
      expect(rule(target: "transfer:#{create(:account, :closed, household: household).id}")).not_to be_valid
    end

    it "la BD tampoco admite una categoría de otro hogar" do
      saved = rule.tap(&:save!)

      expect { saved.update_columns(category_id: create(:category).id) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "rechaza un patrón vacío, importes que no son números y un máximo menor que el mínimo" do
      expect(rule(pattern: "  ")).not_to be_valid
      expect(rule(pattern: "\u0301")).not_to be_valid
      expect(rule(min_input: "diez")).not_to be_valid
      expect(rule(min_input: "20", max_input: "10")).not_to be_valid
    end

    it "una transferencia no lleva beneficiario" do
      transfer = rule(target: "transfer:#{savings.id}", payee: "Ahorro").tap(&:save!)

      expect(transfer.payee).to be_nil
    end
  end

  it "se añade al final y se ordena dentro de su hogar" do
    first, second = Array.new(2) { rule.tap(&:save!) }
    other = create(:categorization_rule)

    second.move!("up")

    expect(household.categorization_rules.ordered).to eq([ second, first ])
    expect(second.reload.move!("up")).to be(false)
    expect(other.reload.position).to eq(0)
  end

  it "archivar la categoría (o su padre) o cerrar una cuenta apaga sus reglas y no vuelven solas" do
    child = create(:category, :child, household: household, parent: food, name: "Súper")
    by_child = rule(category: child).tap(&:save!)
    by_account = rule(account_id: account.id, category: create(:category, household: household)).tap(&:save!)
    transfer = rule(target: "transfer:#{savings.id}").tap(&:save!)
    untouched = rule(category: create(:category, household: household)).tap(&:save!)

    food.archive!
    account.close!
    savings.close!

    expect([ by_child, by_account, transfer ].map { |disabled| disabled.reload.enabled? }).to all(be(false))
    expect(untouched.reload).to be_enabled
    food.unarchive!
    expect(by_child.reload).not_to be_enabled
  end

  it "borrar la categoría o la cuenta borra sus reglas" do
    rule.save!
    rule(target: "transfer:#{savings.id}").save!

    expect { food.destroy! }.to change(described_class, :count).by(-1)
    expect { savings.destroy! }.to change(described_class, :count).by(-1)
  end

  describe "Probar" do
    around { |example| travel_to(Date.new(2026, 12, 20)) { example.run } }

    it "da los movimientos de los últimos 90 días que encajan, sin cambiar nada" do
      match = create(:transaction, account: account, payee: "Mercadona Madrid", date: Date.new(2026, 12, 1))
      create(:transaction, account: account, payee: "Mercadona", date: Date.new(2026, 9, 1))
      create(:transaction, account: account, payee: "Carrefour", date: Date.new(2026, 12, 1))
      create(:transaction, :scheduled, account: account, payee: "Mercadona", date: Date.new(2026, 12, 22))
      create(:transaction, payee: "Mercadona", date: Date.new(2026, 12, 1)) # otro hogar

      expect(rule.trial).to eq([ [ match, "Mercadona Madrid" ] ])
      expect(match.reload.category_id).to be_nil
    end

    it "de un movimiento importado mira el concepto del banco, no el beneficiario" do
      rule(pattern: "MERCADONA", payee: "Súper").save!
      import = stage_statement(account, [ [ "10/12/2026", "COMPRA MERCADONA MADRID", "-20.00" ] ])
      Imports::Commit.call(import)

      expect(Transaction.sole.payee).to eq("Súper")
      expect(rule(pattern: "COMPRA MERCADONA").trial.map(&:last)).to eq([ "COMPRA MERCADONA MADRID" ])
    end
  end
end
