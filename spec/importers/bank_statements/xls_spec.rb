require "rails_helper"

# Lector mínimo de .xls (US-0601). Libros sintéticos.
RSpec.describe BankStatements::Xls do
  def read(bytes)
    described_class.new(bytes).rows
  end

  it "lee textos y números, con el libro en minisectores o en sectores normales" do
    small = [ [ "Fecha", "Importe" ], [ "05/01/2026", 12.5 ], [ "CAFÉ LUNA", -300 ] ]
    large = Array.new(400) { |index| [ "Comercio #{index}", index + 0.25 ] }

    expect(xls_bytes(small).bytesize).to be < 4096 + 2048
    expect(read(xls_bytes(small))).to eq(small)
    expect(read(xls_bytes(large))).to eq(large)
  end

  it "une los textos partidos entre registros CONTINUE, con y sin tildes" do
    rows = Array.new(30) { |index| [ "Panadería número #{index}", "Comercio sin tilde #{index}" ] }

    [ 40, 41, 57 ].each { |size| expect(read(xls_bytes(rows, sst_chunk: size))).to eq(rows), "partido cada #{size}" }
  end

  it "lee los números comprimidos y los textos sueltos que escribe Excel al volver a guardar" do
    integer, cents, negative = (300 << 2) | 2, (1250 << 2) | 3, ((-240 << 2) & 0xFFFFFFFF) | 3
    extra = biff(0x027E, [ 0, 0, 0, integer ].pack("vvvV")) +
      biff(0x00BD, [ 0, 1, 0, cents, 0, negative, 2 ].pack("vvvVvVv")) +
      biff(0x0204, [ 0, 3, 0, 4, 0 ].pack("vvvvC") + "Hola")

    expect(read(xls_bytes([], extra_records: extra))).to eq([ [ 300, 12.5, -2.4, "Hola" ] ])
  end

  it "un fichero que no es un .xls, protegido, cortado o alterado da InvalidFile y no se cuelga" do
    bytes = xls_bytes(Array.new(60) { |index| [ "Comercio #{index}", index + 0.25 ] })
    expect { read("Fecha;Importe") }.to raise_error(described_class::InvalidFile)
    expect { read(xls_bytes([ [ "a" ] ], extra_records: biff(0x002F, "\0\0"))) }.to raise_error(described_class::InvalidFile, /contraseña/)

    random = Random.new(601)
    damaged = Array.new(300) { bytes.dup.tap { |copy| 8.times { copy.setbyte(random.rand(8...copy.bytesize), random.rand(256)) } } }
    damaged += (0..bytes.bytesize).step(97).map { |size| bytes.byteslice(0, size) }
    Timeout.timeout(30) do
      damaged.each do |copy|
        read(copy)
      rescue described_class::InvalidFile
        next
      end
    end
  end

  it "una cadena de sectores circular da InvalidFile" do
    bytes = xls_bytes(Array.new(400) { |index| [ "Comercio #{index}", index ] })
    bytes[512 + 5 * 4, 4] = [ 2 ].pack("V")

    expect { read(bytes) }.to raise_error(described_class::InvalidFile, /circular/)
  end
end
