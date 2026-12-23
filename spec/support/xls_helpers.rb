# Escribe un .xls mínimo (OLE2 + BIFF8) con la forma de los de CaixaBank (US-0601):
# textos en la tabla compartida, números de 8 bytes y sin índice de filas.
# Datos sintéticos, nunca reales. Con `sst_chunk` la tabla de textos se parte en
# registros CONTINUE; con menos de 4096 bytes el libro va en minisectores.
module XlsHelpers
  CAIXABANK_HEADERS = [ "Fecha", "Establecimiento/concepto", "Estado", "Importe" ].freeze

  # Cada fila: [fecha "dd/mm/aaaa", concepto, importe con el signo del banco]
  def caixabank_file(rows, headers: CAIXABANK_HEADERS)
    xls_file([ headers ] + rows.map { |date, concept, amount| [ date, concept, "Resto", amount ] })
  end

  def xls_file(rows, **)
    file = Tempfile.new([ "tarjeta", ".xls" ], binmode: true)
    file.write(xls_bytes(rows, **))
    file.close
    Rack::Test::UploadedFile.new(file.path, "application/vnd.ms-excel", true)
  end

  def xls_bytes(rows, sst_chunk: 8_000, extra_records: "".b)
    strings = rows.flatten.grep(String).uniq
    book = biff(0x0809, [ 0x0600, 0x0005, 0, 0, 0, 0 ].pack("v4V2")) + shared_strings(strings, sst_chunk) + biff(0x000A)
    book << biff(0x0809, [ 0x0600, 0x0010, 0, 0, 0, 0 ].pack("v4V2")) << extra_records
    rows.each_with_index do |row, r|
      row.each_with_index do |value, c|
        case value
        when String then book << biff(0x00FD, [ r, c, 0, strings.index(value) ].pack("vvvV"))
        when Numeric then book << biff(0x0203, [ r, c, 0, value ].pack("vvvE"))
        end
      end
    end
    ole(book << biff(0x000A))
  end

  def biff(type, body = "".b)
    [ type, body.bytesize ].pack("vv") + body
  end

  private
    def shared_strings(strings, chunk_size)
      chunks = [ [ strings.size, strings.size ].pack("VV") ]
      strings.each do |string|
        wide = !string.ascii_only?
        chunks.last << [ string.length, wide ? 1 : 0 ].pack("vC")
        string.each_char do |char|
          chunks << [ wide ? 1 : 0 ].pack("C") if chunks.last.bytesize + 2 > chunk_size
          chunks.last << (wide ? char.encode("UTF-16LE") : char).b
        end
        chunks << "".b if chunks.last.bytesize + 5 > chunk_size
      end
      biff(0x00FC, chunks.shift) + chunks.map { |chunk| biff(0x003C, chunk) }.join
    end

    # Sectores: 0 = FAT, 1 = directorio y, después, los datos
    def ole(book)
      free, last = 0xFFFFFFFF, 0xFFFFFFFE
      mini = book.bytesize < 4096
      data = pad(book, mini ? 64 : 512)
      minisectors = data.bytesize / 64
      data = pad(data, 512)
      sectors = data.bytesize / 512
      fat = [ 0xFFFFFFFD, last ] + (3..sectors + 1).to_a + [ last ]
      fat << last if mini
      raise ArgumentError, "El libro no cabe en una FAT de un sector" if fat.size > 128

      directory = entry("Root Entry", 5, mini ? 2 : last, mini ? data.bytesize : 0) + entry("Workbook", 2, mini ? 0 : 2, book.bytesize)
      header = "\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1".b + "\0".b * 16 + [ 0x3E, 3, 0xFFFE, 9, 6 ].pack("v5") + "\0".b * 10 +
        [ 1, 1, 0, 4096, mini ? sectors + 2 : last, mini ? 1 : 0, last, 0, 0 ].pack("V9")
      file = header + ([ free ] * 108).pack("V*") + (fat + [ free ] * (128 - fat.size)).pack("V*") + pad(directory, 512) + data
      file << ((1...minisectors).to_a + [ last ] + [ free ] * (128 - minisectors)).pack("V*") if mini
      file
    end

    def entry(name, type, start, size)
      encoded = "#{name}\0".encode("UTF-16LE").b
      encoded.ljust(64, "\0") + [ encoded.bytesize, type, 1 ].pack("vCC") + ([ 0xFFFFFFFF ] * 3).pack("V3") + "\0".b * 36 + [ start, size, 0 ].pack("V3")
    end

    def pad(data, size)
      data + "\0".b * (-data.bytesize % size)
    end
end

RSpec.configure { |config| config.include XlsHelpers }
