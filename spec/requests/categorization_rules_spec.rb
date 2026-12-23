require "rails_helper"

# Reglas de categorización en Ajustes (US-0604)
RSpec.describe "Categorization rules", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:food) { create(:category, household: household, name: "Comida") }
  let!(:account) { create(:account, household: household, name: "Corriente") }

  def rule(**attributes)
    create(:categorization_rule, household: household, category: food, **attributes)
  end

  it "sin sesión redirige al login" do
    get categorization_rules_path

    expect(response).to redirect_to(new_session_path)
  end

  context "con sesión" do
    before { sign_in_as(user) }

    it "Ajustes enlaza categorías, reglas y seguridad" do
      get settings_path

      expect(response.body).to include(categories_path, categorization_rules_path, settings_sessions_path)
    end

    it "la lista vacía explica para qué sirven y ofrece crear la primera" do
      get categorization_rules_path

      expect(response.body).to include(I18n.t("categorization_rules.index.empty_title"), new_categorization_rule_path)
    end

    it "crea una regla con sus condiciones" do
      post categorization_rules_path, params: { categorization_rule: {
        pattern: "MERCADONA", match: "contains", target: food.id, payee: "Mercadona", account_id: account.id,
        direction: "out", min_input: "5", max_input: "", enabled: "1"
      } }

      expect(response).to redirect_to(categorization_rules_path)
      expect(CategorizationRule.sole).to have_attributes(household_id: household.id, category_id: food.id, payee: "Mercadona",
                                                         account_id: account.id, direction: "out", min_cents: 500, max_cents: nil)
      follow_redirect!
      expect(response.body).to include("Contiene «MERCADONA»", "Comida", "Beneficiario: Mercadona · Cuenta: Corriente · Salida de dinero · Desde 5,00")
    end

    it "sin destino vuelve al formulario con el error" do
      post categorization_rules_path, params: { categorization_rule: { pattern: "X", match: "contains", target: "" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(CategorizationRule.count).to eq(0)
    end

    it "edita, ordena, apaga, enciende y borra" do
      first = rule
      second = rule(pattern: "LIDL")

      patch categorization_rule_path(second), params: { categorization_rule: { pattern: "ALDI", target: "transfer:#{account.id}" } }
      expect(second.reload).to have_attributes(pattern: "ALDI", counter_account_id: account.id, category_id: nil)
      patch categorization_rule_position_path(second), params: { direction: "up" }
      expect(household.categorization_rules.ordered).to eq([ second, first ])
      delete categorization_rule_activation_path(first)
      expect(first.reload).not_to be_enabled
      post categorization_rule_activation_path(first)
      expect(first.reload).to be_enabled
      expect { delete categorization_rule_path(first) }.to change(CategorizationRule, :count).by(-1)
    end

    it "avisa de la regla apagada por su categoría archivada y no deja encenderla" do
      disabled = rule
      food.archive!

      get categorization_rules_path
      expect(response.body).to include(I18n.t("categorization_rules.index.archived_category"))
      post categorization_rule_activation_path(disabled)
      expect(disabled.reload).not_to be_enabled
      expect(flash[:error]).to be_present
    end

    it "Probar enseña los movimientos que encajan sin cambiarlos" do
      movement = create(:transaction, account: account, payee: "Mercadona Sol", date: 3.days.ago.to_date)

      get categorization_rule_trial_path(rule)

      expect(response.body).to include("Mercadona Sol", "Encaja 1 movimiento.")
      expect(movement.reload.category_id).to be_nil
    end

    it "la fila del extracto dice la regla y el beneficiario" do
      rule(payee: "Mercadona")
      import = stage_statement(account, [ [ "10/02/2026", "COMPRA MERCADONA", "-20.00" ] ])

      get account_import_path(account, import)

      expect(response.body).to include("Regla: MERCADONA", "Se guardará como «Mercadona»", "1 fila propuesta")
    end

    it "la lista no hace una consulta por regla" do
      queries = lambda do
        count = 0
        ActiveSupport::Notifications.subscribed(->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) }, "sql.active_record") do
          get categorization_rules_path
        end
        count
      end
      rule(account_id: account.id)
      queries.call
      one = queries.call
      3.times { rule(account_id: account.id) }

      expect(queries.call).to eq(one)
    end

    it "no deja ver ni tocar las reglas de otro hogar" do
      foreign = create(:categorization_rule)

      get edit_categorization_rule_path(foreign)
      expect(response).to have_http_status(:not_found)
      get categorization_rule_trial_path(foreign)
      expect(response).to have_http_status(:not_found)
      patch categorization_rule_position_path(foreign), params: { direction: "up" }
      expect(response).to have_http_status(:not_found)
      delete categorization_rule_activation_path(foreign)
      expect(response).to have_http_status(:not_found)
      expect { delete categorization_rule_path(foreign) }.not_to change(CategorizationRule, :count)
    end
  end
end
