# Extractos sintéticos con el formato de Sabadell (SPK-0008 §1), nunca reales.
# Cada fila: [fecha "dd/mm/aaaa", concepto, importe, referencia 1 (opcional)]
module StatementHelpers
  def statement_file(rows, balance: 1_000)
    saldo = BigDecimal(balance.to_s)
    lines = rows.map do |date, concept, amount, reference|
      saldo += BigDecimal(amount.to_s)
      [ date, concept, date, format("%.2f", BigDecimal(amount.to_s)), format("%.2f", saldo), reference, nil ].join("|")
    end
    file = Tempfile.new([ "extracto", ".txt" ], binmode: true)
    file.write("#{lines.join("\n")}\n".encode("Windows-1252"))
    file.close
    Rack::Test::UploadedFile.new(file.path, "text/plain")
  end

  def stage_statement(account, rows, **options)
    result = Imports::Stage.call(account: account, file: statement_file(rows, **options))
    raise "El extracto no se ha cargado: #{result.errors.presence || result.problem}" unless result.success?

    result.import
  end

  def import_rows(import)
    ImportRow.where(import_id: import.id).includes(:import).order(:line).to_a
  end
end

RSpec.configure { |config| config.include StatementHelpers }
