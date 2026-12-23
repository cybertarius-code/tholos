# Lectores de extractos, uno por banco (US-0601). Cada uno sabe si un fichero es
# suyo (`reads?`), así que no hay que preguntar de qué banco es.
module BankStatements
  # Lo que cambia en cada movimiento: tarjeta enmascarada, fechas,
  # identificadores (cuatro cifras o más, solas o entre letras) y códigos de
  # pedido que alternan letras y cifras (AMAZON* 1A2BC3DE4)
  VARIABLE_PART = %r{\S*\d[\dX*]*[X*]{2,}\S*|\b\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?\b|\S*\d{4,}\S*|\b(?=\w*\d[a-z]+\d)\w{7,}\b}i
  # Inicios de concepto que por sí solos no dicen de quién es (SPK-0008 §1)
  GENERIC = /\A(?:COMPRA TARJ\.?|ADEUDO RECIBO|ABONO TRANSFERENCIA|TRANSFERENCIA (?:A|DE)|(?:PAGO|ABONO) BIZUM(?: (?:A|DE))?)\z/i

  def self.readers
    [ Sabadell, CaixabankCard ]
  end

  # El lector del fichero, o nil si no es de ningún banco admitido
  def self.reader_for(path)
    readers.find { |reader| reader.reads?(path) }
  end

  # Texto para una regla a partir de un concepto (US-0605): el trozo más largo
  # sin partes variables, seguido, porque la regla busca texto literal.
  #   "COMPRA TARJ. 1234XXXXXXXX5678 FARMACIA SOL" => "FARMACIA SOL"
  def self.suggested_pattern(concept)
    pieces = concept.to_s.squish.split(VARIABLE_PART).map { |piece| piece.gsub(/\A[\s,:;*-]+|[\s,:;*-]+\z/, "") }.compact_blank
    specific = pieces.grep_v(GENERIC)
    (specific.presence || pieces).max_by(&:length)
  end
end
