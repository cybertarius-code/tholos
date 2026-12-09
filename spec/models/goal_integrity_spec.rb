require "rails_helper"

# Lo que garantiza la BD aunque se salte el modelo (PRD-F4 §5, US-0401)
RSpec.describe Goal, "database integrity" do
  let!(:household) { create(:household) }
  let!(:savings) { create(:account, household: household, kind: "savings") }

  def insert(overrides = {})
    described_class.transaction(requires_new: true) do
      described_class.insert!({ household_id: household.id, name: "Fondo", kind: "savings", direction: "build_up",
                                target_cents: 1_000_000, currency: "EUR", progress_source: "contributions" }.merge(overrides))
    end
  end

  it "admite una fila correcta, activa y con importe inicial 0 por defecto" do
    insert
    expect(described_class.last).to have_attributes(status: "active", starting_cents: 0)
  end

  it "rechaza un objetivo no positivo y un importe inicial negativo" do
    expect { insert(target_cents: 0) }.to raise_error(ActiveRecord::CheckViolation, /goals_objetivo_positivo/)
    expect { insert(starting_cents: -1) }.to raise_error(ActiveRecord::CheckViolation, /goals_inicial_no_negativo/)
  end

  it "exige cuenta con la fuente cuenta, y solo con ella" do
    expect { insert(progress_source: "account") }.to raise_error(ActiveRecord::CheckViolation, /goals_fuente_cuenta_con_cuenta/)
    expect { insert(account_id: savings.id) }.to raise_error(ActiveRecord::CheckViolation, /goals_cuenta_solo_con_fuente_cuenta/)
  end

  it "la dirección sale del tipo y una hucha avanza con aportaciones" do
    expect { insert(kind: "debt_payoff") }.to raise_error(ActiveRecord::CheckViolation, /goals_direccion_del_tipo/)
    expect { insert(direction: "pay_down") }.to raise_error(ActiveRecord::CheckViolation, /goals_direccion_del_tipo/)
    expect { insert(kind: "sinking_fund", progress_source: "account", account_id: savings.id) }
      .to raise_error(ActiveRecord::CheckViolation, /goals_hucha_con_aportaciones/)
  end

  it "rechaza una fecha objetivo anterior al inicio y valores fuera de lista" do
    expect { insert(starts_on: Date.new(2027, 1, 1), target_on: Date.new(2026, 12, 31)) }
      .to raise_error(ActiveRecord::CheckViolation, /goals_fin_tras_inicio/)
    expect { insert(kind: "gift") }.to raise_error(ActiveRecord::CheckViolation, /goals_kind_check/)
    expect { insert(status: "done") }.to raise_error(ActiveRecord::CheckViolation, /goals_status_check/)
    expect { insert(priority: "urgent") }.to raise_error(ActiveRecord::CheckViolation, /goals_priority_check/)
    expect { insert(progress_source: "magic") }.to raise_error(ActiveRecord::CheckViolation, /goals_progress_source_check/)
  end

  it "la cuenta es del mismo hogar y la meta va en su moneda" do
    other = create(:account, kind: "savings")
    expect { insert(progress_source: "account", account_id: other.id) }
      .to raise_error(ActiveRecord::InvalidForeignKey, /goals_account_household_fk/)
    expect { insert(progress_source: "account", account_id: savings.id, currency: "USD") }
      .to raise_error(ActiveRecord::InvalidForeignKey, /goals_account_currency_fk/)
  end
end
