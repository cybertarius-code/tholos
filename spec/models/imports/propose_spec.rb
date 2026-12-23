require "rails_helper"

# Propuestas al importar un extracto (US-0603)
RSpec.describe Imports::Propose do
  let(:checking) { create(:account, name: "Corriente", opening_date: Date.new(2026, 1, 1)) }
  let(:household) { checking.household }
  let(:savings) { create(:account, household: household, name: "Ahorro", opening_date: Date.new(2026, 1, 1)) }
  let(:dollars) { create(:account, household: household, name: "Dólares", currency: "USD", opening_date: Date.new(2026, 1, 1)) }
  let(:food) { create(:category, household: household, name: "Alimentación") }

  around { |example| travel_to(Date.new(2026, 1, 31)) { example.run } }

  def expense(cents, day, account: checking, **attributes)
    create(:transaction, account: account, amount_cents: cents, date: Date.new(2026, 1, day), **attributes)
  end

  def first_row(import) = import_rows(import).first

  describe "ya registrado" do
    it "enlaza el movimiento apuntado a mano con el mismo importe a ± 7 días, sin crear nada" do
      movement = expense(-2_340, 12)

      import = nil
      expect { import = stage_statement(checking, [ [ "13/01/2026", "MERCADO", "-23.40" ] ]) }.not_to change(Transaction, :count)
      expect(first_row(import)).to have_attributes(proposal: "recorded", matched_transaction_id: movement.id)
      expect(first_row(import)).to be_proposed
      expect(first_row(import)).not_to be_locked
      expect(movement.reload.import_ref).to be_nil
    end

    it "un recibo programado se propone y al confirmar queda conciliado" do
      receipt = expense(-4_500, 5, status: "scheduled")
      import = stage_statement(checking, [ [ "07/01/2026", "ADEUDO RECIBO", "-45.00" ] ])

      expect(first_row(import).matched_transaction_id).to eq(receipt.id)
      expect(Imports::Commit.call(import)).to have_attributes(created: 0, linked: 1)
      expect(receipt.reload).to have_attributes(status: "cleared", import_ref: be_present)
    end

    it "no propone lo que está a más de 7 días, en otra cuenta, con otro signo o ya enlazado" do
      expense(-2_340, 21)
      expense(-2_340, 13, account: savings)
      expense(2_340, 13)
      expense(-2_340, 13, import_ref: "enlazado")

      expect(first_row(stage_statement(checking, [ [ "13/01/2026", "MERCADO", "-23.40" ] ]))).to be_undecided
    end

    it "con dos movimientos que encajan no propone ninguno" do
      2.times { expense(-2_340, 12) }

      expect(first_row(stage_statement(checking, [ [ "13/01/2026", "MERCADO", "-23.40" ] ]))).to have_attributes(undecided?: true, proposal: "none")
    end

    it "dos filas gemelas con un solo movimiento quedan sin decidir" do
      expense(-240, 13)
      import = stage_statement(checking, [ [ "13/01/2026", "CAFETERIA", "-2.40" ], [ "13/01/2026", "CAFETERIA", "-2.40" ] ])

      expect(import_rows(import)).to all(be_undecided)
    end
  end

  describe "transferencia entre dos extractos" do
    let!(:out) { stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ] ]) }
    let!(:into) { stage_statement(savings, [ [ "12/01/2026", "TRASPASO", "300.00" ] ]) }

    it "propone los dos lados, también el del extracto que ya estaba cargado" do
      expect(first_row(out)).to have_attributes(proposal: "transfer", counter_account_id: savings.id, counter_amount_cents: nil)
      expect(first_row(into)).to have_attributes(proposal: "transfer", counter_account_id: checking.id)
    end

    it "solo se crea una, se confirme antes el extracto que se confirme" do
      [ [ out, into ], [ into, out ] ].each do |first, second|
        ActiveRecord::Base.transaction do
          expect(Imports::Commit.call(first)).to have_attributes(created: 2, linked: 0)
          expect(first_row(second)).to have_attributes(proposal: "recorded", counter_account_id: nil, matched_transaction_id: be_present)
          expect(Imports::Commit.call(second)).to have_attributes(created: 0, linked: 1)
          expect(Transfer.count).to eq(1)
          expect(Transaction.pluck(:import_ref)).to all(be_present)
          raise ActiveRecord::Rollback
        end
      end
    end

    it "vale también si el usuario decidió a mano la transferencia del otro extracto" do
      first_row(into).update!(decision: "")
      first_row(into).update!(decision: "transfer:#{checking.id}")

      Imports::Commit.call(out)
      Imports::Commit.call(into)

      expect(Transfer.count).to eq(1)
    end

    it "no toca una fila que el usuario decidió de otra forma" do
      first_row(into).update!(decision: "skip")

      Imports::Commit.call(out)

      expect(first_row(into)).to have_attributes(skipped: true, proposal: "none")
    end
  end

  it "a más de 2 días y sin referencia no propone la transferencia" do
    out = stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ] ])
    into = stage_statement(savings, [ [ "13/01/2026", "TRASPASO", "300.00" ] ])

    expect([ first_row(out), first_row(into) ]).to all(be_undecided)
  end

  it "con dos traspasos iguales no elige, y decididos a mano no se duplican" do
    out = stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ], [ "11/01/2026", "PARA AHORRO", "-300.00" ] ])
    into = stage_statement(savings, [ [ "10/01/2026", "TRASPASO", "300.00" ], [ "11/01/2026", "TRASPASO", "300.00" ] ])
    expect(import_rows(out) + import_rows(into)).to all(be_undecided)

    import_rows(out).each { |row| row.update!(decision: "transfer:#{savings.id}") }
    import_rows(into).each { |row| row.update!(decision: "transfer:#{checking.id}") }
    Imports::Commit.call(out)

    expect(Imports::Commit.call(into)).to have_attributes(created: 0, linked: 2)
    expect(Transfer.count).to eq(2)
  end

  it "el mismo extracto cargado dos veces cuenta como un solo candidato" do
    copies = Array.new(2) { stage_statement(savings, [ [ "10/01/2026", "TRASPASO", "300.00" ] ]) }
    out = stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ] ])

    expect(first_row(out)).to be_proposal_transfer
    expect(first_row(copies.last)).to be_proposal_transfer
  end

  it "no mira los extractos de otro hogar ni los de cuentas cerradas" do
    other = create(:account, opening_date: Date.new(2026, 1, 1))
    closed = create(:account, household: household, opening_date: Date.new(2026, 1, 1))
    [ other, closed ].each { |account| stage_statement(account, [ [ "10/01/2026", "TRASPASO", "300.00" ] ]) }
    closed.close!

    expect(first_row(stage_statement(checking, [ [ "10/01/2026", "PARA AHORRO", "-300.00" ] ]))).to be_undecided
  end

  describe "entre monedas, por la referencia del banco" do
    let(:usd_rows) { [ [ "10/01/2026", "TRANSFERENCIA A", "-1000.00", "0001234" ], [ "10/01/2026", "COMISIONES", "-12.00", "0001234" ] ] }
    let(:eur_rows) { [ [ "13/01/2026", "TRANSFERENCIA DE", "870.50", "0001234" ] ] }

    it "rellena el importe de la otra cuenta y deja la comisión sin decidir" do
      usd = stage_statement(dollars, usd_rows)
      eur = stage_statement(checking, eur_rows)
      sent, fee = import_rows(usd)

      expect(sent).to have_attributes(bank_reference: "0001234", proposal: "transfer", counter_account_id: checking.id, counter_amount_cents: 87_050)
      expect(first_row(eur)).to have_attributes(proposal: "transfer", counter_account_id: dollars.id, counter_amount_cents: 100_000)
      expect(fee).to be_undecided
    end

    it "se confirma una sola transferencia, con el importe de cada extracto" do
      usd = stage_statement(dollars, usd_rows)
      eur = stage_statement(checking, eur_rows)
      import_rows(usd).last.update!(decision: food.id.to_s)

      expect(Imports::Commit.call(eur)).to be_success
      expect(Imports::Commit.call(usd)).to have_attributes(created: 1, linked: 1, failed_line: nil)
      transfer = Transfer.includes(:legs).sole
      expect([ transfer.outflow.amount_cents, transfer.inflow.amount_cents ]).to eq([ -100_000, 87_050 ])
    end

    it "la comisión no se empareja aunque su transferencia ya esté decidida" do
      stage_statement(checking, eur_rows)
      expense(-100_000, 10, account: dollars)
      sent, fee = import_rows(stage_statement(dollars, usd_rows))

      expect(sent).to be_proposal_recorded
      expect(fee).to be_undecided
    end

    it "si el importe escrito a mano no es el del otro extracto, su fila vuelve a quedar sin decidir" do
      usd = stage_statement(dollars, usd_rows)
      eur = stage_statement(checking, eur_rows)
      sent, fee = import_rows(usd)
      sent.update!(counter_amount_input: "900")
      fee.update!(decision: "skip")

      Imports::Commit.call(usd)

      expect(first_row(eur)).to have_attributes(undecided?: true, proposal: "none")
    end
  end

  it "cambiar la decisión manda y deja de contar como propuesta; corregir el concepto, no" do
    expense(-2_340, 12)
    import = stage_statement(checking, [ [ "13/01/2026", "MERCADO", "-23.40" ] ])
    row = first_row(import)
    expect(ImportRow.summary(import.id)).to eq(total: 1, undecided: 0, proposed: 1)

    row.update!(concept: "Mercado central", decision: row.decision)
    expect(row).to be_proposal_recorded
    row.update!(decision: food.id.to_s)

    expect(row.reload).to have_attributes(proposal: "none", category_id: food.id, matched_transaction_id: nil)
    expect(ImportRow.summary(import.id)).to eq(total: 1, undecided: 0, proposed: 0)
  end

  it "si se borra el movimiento propuesto, la fila vuelve a quedar sin decidir" do
    movement = expense(-2_340, 12)
    import = stage_statement(checking, [ [ "13/01/2026", "MERCADO", "-23.40" ] ])
    movement.destroy!

    expect(first_row(import)).to be_undecided
    expect(ImportRow.summary(import.id)).to include(undecided: 1, proposed: 0)
  end

  it "propone sin una consulta por fila" do
    count_for = lambda do |days|
      rows = days.map { |day| [ format("%02d/01/2026", day), "COMPRA #{day}", "-#{day}.10" ] }
      days.each { |day| expense(-(day * 100 + 10), day) }
      import = stage_statement(checking, rows)
      import_rows(import).each { |row| row.update!(decision: "") }
      queries = 0
      ActiveSupport::Notifications.subscribed(->(*, payload) { queries += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) }, "sql.active_record") do
        described_class.call(import)
      end
      expect(import_rows(import)).to all(be_proposal_recorded)
      queries
    end

    expect(count_for.call((10..20).to_a)).to eq(count_for.call([ 3 ]))
  end

  it "carga 2 000 filas, con sus propuestas, en menos de 10 s" do
    rows = Array.new(2_000) { |index| [ format("%02d/01/2026", 2 + index % 28), "COMPRA #{index}", "-#{index + 1}.10" ] }
    file = statement_file(rows)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = Imports::Stage.call(account: checking, file: file)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    expect(result).to be_success
    expect(ImportRow.where(import_id: result.import.id).count).to eq(2_000)
    expect(elapsed).to be < 10
  end
end
