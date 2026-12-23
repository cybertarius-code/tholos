module BankStatements
  # Extracto de Sabadell (SPK-0008 §1): .txt separado por "|", en Windows-1252 y
  # sin fila de títulos. Siete campos: fecha de operación, concepto, fecha
  # valor, importe con signo y punto decimal, saldo y dos referencias.
  class Sabadell < CsvImporter::Base
    HEADERS = %w[ fecha concepto fecha_valor importe saldo referencia_1 referencia_2 ].freeze
    TO_CENTS = ->(value) { (value * 100).round.to_i }

    # Lo que cambia en cada movimiento: tarjeta enmascarada, fechas e
    # identificadores (cuatro cifras o más, solas o entre letras)
    VARIABLE_PART = %r{\S*\d[\dX*]*[X*]{2,}\S*|\b\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?\b|\S*\d{4,}\S*}i
    # Inicios de concepto que por sí solos no dicen de quién es (SPK-0008 §1)
    GENERIC = /\A(?:COMPRA TARJ\.?|ADEUDO RECIBO|ABONO TRANSFERENCIA|TRANSFERENCIA (?:A|DE)|(?:PAGO|ABONO) BIZUM(?: (?:A|DE))?)\z/i

    model ImportRow
    csv col_sep: "|", encoding: "Windows-1252:UTF-8", headers: HEADERS

    # La fecha del movimiento es la de operación
    column :date, header: "fecha", required: true, transform: ->(value) { Date.strptime(value, "%d/%m/%Y") }
    column :concept, header: "concepto", required: true
    column :amount_cents, header: "importe", type: :decimal, required: true, transform: TO_CENTS
    column :balance_cents, header: "saldo", type: :decimal, required: true, transform: TO_CENTS
    # La misma en los dos lados de una transferencia y en su comisión (US-0603)
    column :bank_reference, header: "referencia_1", transform: ->(value) { value.to_s.strip.presence }

    # Texto para una regla a partir de un concepto (US-0605): el trozo más largo
    # sin partes variables, seguido, porque la regla busca texto literal.
    #   "COMPRA TARJ. 1234XXXXXXXX5678 FARMACIA SOL" => "FARMACIA SOL"
    def self.suggested_pattern(concept)
      pieces = concept.to_s.squish.split(VARIABLE_PART).map { |piece| piece.gsub(/\A[\s,:;-]+|[\s,:;-]+\z/, "") }.compact_blank
      specific = pieces.grep_v(GENERIC)
      (specific.presence || pieces).max_by(&:length)
    end
  end
end
