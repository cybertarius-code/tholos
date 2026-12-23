module BankStatements
  # Lee los valores de la primera hoja de un .xls (Excel 97-2003, BIFF8): textos
  # y números, sin formatos, fechas ni fórmulas. Es lo justo para un extracto; la
  # gema `spreadsheet` devuelve vacías las hojas sin índice de filas, como las de
  # CaixaBank. El fichero lo sube un usuario: cualquier incoherencia es InvalidFile.
  #
  #   BankStatements::Xls.rows(path) # => [["Fecha", "Importe"], ["05/01/2026", 12.5]]
  class Xls
    InvalidFile = Class.new(StandardError)

    SIGNATURE = "\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1".b.freeze
    # Sectores especiales del contenedor OLE2: a partir de aquí no son datos
    LAST_SECTOR = 0xFFFFFFFA
    BOF, EOF, CONTINUE, FILEPASS = 0x0809, 0x000A, 0x003C, 0x002F
    SST, LABEL, LABELSST, NUMBER, RK, MULRK = 0x00FC, 0x0204, 0x00FD, 0x0203, 0x027E, 0x00BD
    WORKSHEET = 0x0010

    def self.file?(path)
      File.binread(path, SIGNATURE.bytesize) == SIGNATURE
    end

    def self.rows(path)
      new(File.binread(path)).rows
    end

    def initialize(data)
      @data = data
    end

    # Las filas con algún valor, en orden
    def rows
      @strings = []
      @cells = Hash.new { |cells, row| cells[row] = [] }
      read_records(workbook)
      @cells.sort.map(&:last)
    rescue NoMethodError, TypeError, RangeError, ArgumentError, EncodingError
      # Un dato que falta o no cuadra: unpack ha devuelto nil fuera del fichero
      raise InvalidFile, "El .xls está dañado"
    end

    private
      def invalid!(reason)
        raise InvalidFile, reason
      end

      # --- Contenedor OLE2: cada flujo es una cadena de sectores ---

      def workbook
        invalid!("No es un .xls") unless @data.start_with?(SIGNATURE)

        @sector_size = 1 << sector_shift(30, 9..12)
        mini_size = 1 << sector_shift(32, 6..6)
        directory_start, mini_cutoff, mini_fat_start = @data.unpack1("V", offset: 48), *@data.unpack("VV", offset: 56)
        @fat = fat_sectors.flat_map { |sector| sector_at(sector).unpack("V*") }

        entries = stream(directory_start).scan(/.{128}/mn)
        entry = entries.find { |candidate| entry_name(candidate) == "Workbook" } || invalid!("No tiene libro de Excel 97-2003")
        start, size = entry.unpack("VV", offset: 116)
        return stream(start).byteslice(0, size) if size >= mini_cutoff

        container = stream(entries.first.unpack1("V", offset: 116))
        chain(start, stream(mini_fat_start).unpack("V*")).map { |sector| container.byteslice(sector * mini_size, mini_size) }.join.byteslice(0, size)
      end

      def sector_shift(offset, allowed)
        shift = @data.unpack1("v", offset: offset)
        allowed.cover?(shift) ? shift : invalid!("Tamaño de sector desconocido")
      end

      # Los 109 primeros están en la cabecera; los demás, en su propia cadena
      def fat_sectors
        sectors = @data.unpack("V109", offset: 76)
        following = @data.unpack1("V", offset: 68)
        seen = {}
        while following < LAST_SECTOR
          invalid!("Cadena de sectores circular") if seen[following]
          seen[following] = true
          *more, following = sector_at(following).unpack("V*")
          sectors.concat(more)
        end
        sectors.select { |sector| sector < LAST_SECTOR }.uniq
      end

      def sector_at(number)
        @data.byteslice((number + 1) * @sector_size, @sector_size).presence || invalid!("Falta un sector")
      end

      def stream(start)
        chain(start, @fat).map { |sector| sector_at(sector) }.join
      end

      def chain(start, table)
        sectors = {}
        while start < LAST_SECTOR
          invalid!("Cadena de sectores circular") if sectors[start]
          sectors[start] = true
          start = table.fetch(start) { invalid!("Falta un sector") }
        end
        sectors.keys
      end

      def entry_name(entry)
        length = entry.unpack1("v", offset: 64)
        entry.byteslice(0, [ length - 2, 0 ].max).force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
      end

      # --- Registros BIFF8: tipo, longitud y contenido ---

      def read_records(book)
        sheet = false
        position = 0
        while position + 4 <= book.bytesize
          type, length = book.unpack("vv", offset: position)
          body = book.byteslice(position + 4, length)
          position += 4 + length

          case type
          when BOF
            version, kind = body.unpack("vv")
            invalid!("Versión de Excel no admitida") unless version == 0x0600
            sheet = kind == WORKSHEET
          when FILEPASS then invalid!("Está protegido con contraseña")
          when SST
            chunks = [ body ]
            while book.unpack1("v", offset: position) == CONTINUE
              length = book.unpack1("v", offset: position + 2)
              chunks << book.byteslice(position + 4, length)
              position += 4 + length
            end
            @strings = SharedStrings.new(chunks).to_a
          when EOF then break if sheet
          else read_cell(type, body) if sheet
          end
        end
      end

      def read_cell(type, body)
        row, column = body.unpack("vv")
        case type
        when LABELSST then @cells[row][column] = @strings.fetch(body.unpack1("V", offset: 6)) { invalid!("Falta un texto") }
        when LABEL then @cells[row][column] = SharedStrings.new([ body.byteslice(6..) ], count: 1).to_a.first
        when NUMBER then @cells[row][column] = number(body.unpack1("E", offset: 6))
        when RK then @cells[row][column] = rk(body.unpack1("V", offset: 6))
        when MULRK
          ((body.bytesize - 6) / 6).times { |index| @cells[row][column + index] = rk(body.unpack1("V", offset: 6 + index * 6)) }
        end
      end

      # Número comprimido: bit 0, dividido entre 100; bit 1, entero de 30 bits
      def rk(value)
        number = value[1] == 1 ? [ value ].pack("V").unpack1("l<") >> 2 : [ 0, value & 0xFFFFFFFC ].pack("VV").unpack1("E")
        number(value[0] == 1 ? number / 100.0 : number)
      end

      def number(value)
        value.to_i == value ? value.to_i : value
      end

      # Tabla de textos. Puede seguir en registros CONTINUE; un texto partido
      # repite al empezar el siguiente si va en uno o dos bytes por carácter.
      class SharedStrings
        def initialize(chunks, count: nil)
          @chunks = chunks
          @chunk = 0
          @position = count ? 0 : 8
          @count = count || chunks.first.unpack1("V", offset: 4)
        end

        def to_a
          Array.new([ @count, @chunks.sum(&:bytesize) ].min) { read_string }
        end

        private
          def read_string
            length, flags = take(3).unpack("vC")
            runs = flags[3] == 1 ? take(2).unpack1("v") : 0
            extended = flags[2] == 1 ? take(4).unpack1("V") : 0
            text = read_characters(length, wide: flags[0] == 1)
            skip(runs * 4 + extended)
            text
          end

          def read_characters(length, wide:)
            text = +""
            loop do
              size = wide ? 2 : 1
              count = [ length, available / size ].min
              raw = take(count * size)
              text << raw.force_encoding(wide ? Encoding::UTF_16LE : Encoding::ISO_8859_1).encode(Encoding::UTF_8)
              length -= count
              return text if length.zero?

              next_chunk
              wide = take(1).getbyte(0)[0] == 1
            end
          end

          def available = @chunks[@chunk].bytesize - @position

          def next_chunk
            @chunk += 1
            @position = 0
            raise InvalidFile, "Falta un texto" if @chunk >= @chunks.size
          end

          def take(size)
            next_chunk if available.zero? && size.positive?
            raise InvalidFile, "Texto cortado" if available < size

            @chunks[@chunk].byteslice(@position, size).tap { @position += size }
          end

          def skip(size)
            while size.positive?
              next_chunk if available.zero?
              step = [ size, available ].min
              @position += step
              size -= step
            end
          end
      end
  end
end
