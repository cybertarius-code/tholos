require "csv"

module BankStatements
  # Movimientos de una tarjeta de CaixaBank (US-0601): un .xls con las columnas
  # Fecha, Establecimiento/concepto, Estado e Importe, del más reciente al más
  # antiguo. No trae saldo ni referencias. Los cargos vienen en positivo y los
  # pagos y abonos en negativo, al revés que en Tholos, así que se cambia el signo.
  class CaixabankCard < CsvImporter::Base
    HEADERS = [ "Fecha", "Establecimiento/concepto", "Estado", "Importe" ].freeze

    model ImportRow

    column :date, header: "Fecha", required: true, transform: ->(value) { Date.strptime(value, "%d/%m/%Y") }
    column :concept, header: "Establecimiento/concepto", required: true
    column :amount_cents, header: "Importe", type: :decimal, required: true, transform: ->(value) { -(value * 100).round.to_i }

    def self.reads?(path)
      Xls.file?(path) && Xls.rows(path).first&.first(HEADERS.size) == HEADERS
    rescue Xls::InvalidFile
      false
    end

    # csv_importer lee texto: la hoja pasa por un CSV temporal, que se borra al acabar
    def initialize(path, **options)
      @source = path
      @csv = Tempfile.new([ "caixabank", ".csv" ])
      super(@csv.path, **options)
    end

    def call
      Xls.rows(@source).each { |row| @csv.write(CSV.generate_line(row)) }
      @csv.close
      super
    ensure
      @csv.close!
    end
  end
end
