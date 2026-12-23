require "rails_helper"

# Cargar los movimientos de una tarjeta de CaixaBank (US-0601). Ficheros
# sintéticos con la forma del real, nunca reales.
RSpec.describe Imports::Stage, "con una tarjeta de CaixaBank" do
  let(:card) { create(:account, name: "Tarjeta", kind: "credit_card", opening_balance_cents: 0, opening_date: Date.new(2026, 1, 1)) }
  let(:movements) do
    [ [ "07/01/2026", "AVANCE DE PAGO", -300.0 ], [ "06/01/2026", "CAFETERIA LUNA", 2.4 ], [ "06/01/2026", "CAFETERIA LUNA", 2.4 ],
      [ "05/01/2026", "Panadería Sol", 1234.56 ], [ "31/12/2025", "LIBRERIA MAR", 20 ] ]
  end

  def stage(rows = movements, **)
    described_class.call(account: card, file: caixabank_file(rows, **))
  end

  def rows_of(result)
    ImportRow.where(import_id: result.import.id).includes(:import).order(:line).to_a
  end

  it "reconoce el banco y carga fecha, concepto e importe: los cargos restan y los pagos suman" do
    rows = rows_of(stage)

    expect(rows.map { |row| [ row.line, row.date.iso8601, row.concept, row.amount_cents, row.balance_cents, row.occurrence, row.proposal ] }).to eq([
      [ 1, "2026-01-07", "AVANCE DE PAGO", 30_000, nil, 1, "none" ],
      [ 2, "2026-01-06", "CAFETERIA LUNA", -240, nil, 1, "none" ],
      [ 3, "2026-01-06", "CAFETERIA LUNA", -240, nil, 2, "none" ],
      [ 4, "2026-01-05", "Panadería Sol", -123_456, nil, 1, "none" ],
      [ 5, "2025-12-31", "LIBRERIA MAR", -2_000, nil, 1, "before_cutoff" ]
    ])
    expect(rows).to all(be_original)
  end

  it "al reimportar sale todo duplicado, y en un extracto más largo solo entra lo nuevo" do
    first = stage
    category = create(:category, household: card.household)
    rows_of(first).reject(&:locked?).each { |row| row.update!(decision: category.id.to_s) }
    expect(Imports::Commit.call(first.import)).to be_success
    expect(card.balance_cents).to eq(30_000 - 240 - 240 - 123_456)

    expect(rows_of(stage).map(&:proposal)).to eq(%w[ duplicate duplicate duplicate duplicate before_cutoff ])

    longer = stage([ [ "08/01/2026", "CAFETERIA LUNA", 2.4 ], [ "06/01/2026", "CAFETERIA LUNA", 2.4 ] ] + movements)
    # Tres cafés iguales el día 6: los dos primeros ya estaban
    expect(rows_of(longer).map(&:proposal)).to eq(%w[ none duplicate duplicate duplicate none duplicate before_cutoff ])
  end

  it "casa el pago de la tarjeta con el extracto de la cuenta de Sabadell" do
    checking = create(:account, household: card.household, opening_balance_cents: 100_000, opening_date: Date.new(2026, 1, 1))
    stage_statement(checking, [ [ "07/01/2026", "RECIBO TARJETA", "-300.00" ] ])

    expect(rows_of(stage).first).to have_attributes(proposal: "transfer", counter_account_id: checking.id)
  end

  it "con filas malas no carga nada y da cada error con su línea del Excel" do
    result = stage([ [ "05/01/2026", "CAFETERIA LUNA", 2.4 ], [ "2026", "CAFETERIA LUNA", 2.4 ], [ "05/01/2026", "CAFETERIA LUNA", "dos" ], [ "05/01/2026", nil, 1 ] ])

    expect(result.errors.map { |error| error[:line] }).to eq([ 3, 4, 5 ])
    expect(result.errors.map { |error| error[:message] }).to match([ /\AFecha:/, /\AImporte:/, /\AEstablecimiento/ ])
    expect(Import.count).to eq(0)
  end

  it "un .xls con otras columnas o dañado no es de un banco admitido" do
    damaged = Tempfile.new([ "tarjeta", ".xls" ], binmode: true)
    damaged.write(BankStatements::Xls::SIGNATURE + "nada")
    damaged.close

    expect(stage(headers: %w[ Fecha Concepto Saldo Importe ]).problem).to eq(:wrong_format)
    expect(described_class.call(account: card, file: Rack::Test::UploadedFile.new(damaged.path)).problem).to eq(:wrong_format)
    expect(Import.count).to eq(0)
  end

  it "la BD exige saldo o número de aparición, y no los dos" do
    row = rows_of(stage).first

    expect { ImportRow.transaction(requires_new: true) { row.update_column(:balance_cents, 1) } }.to raise_error(ActiveRecord::StatementInvalid)
    expect { ImportRow.transaction(requires_new: true) { row.update_column(:occurrence, nil) } }.to raise_error(ActiveRecord::StatementInvalid)
  end
end
