require "net/http"

module ExchangeRates
  # Tipos de referencia del BCE (US-0606): descarga el XML y lo guarda. Se carga
  # siempre el de los últimos 90 días, no el del día: así los huecos se rellenan
  # solos, y repetirlo no duplica nada. Un fichero ilegible, vacío o con un tipo
  # imposible se rechaza entero y no cambia nada.
  class Ecb
    RECENT = URI("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist-90d.xml").freeze
    # Todo desde 1999 (varios MB): solo para fechas más antiguas, a mano
    HISTORY = URI("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist.xml").freeze

    BATCH = 5_000

    # El servidor responde, pero no con el fichero: se puede reintentar
    class Unavailable < StandardError; end
    # El fichero no es lo que se espera: reintentar no lo arregla
    class InvalidFeed < StandardError; end

    # Devuelve cuántos tipos trae el fichero
    def self.import!(url = RECENT, since: nil)
      rows = parse(fetch(url))
      rows.select! { |row| row[:date] >= since } if since
      ExchangeRate.transaction do
        rows.each_slice(BATCH) { |slice| ExchangeRate.upsert_all(slice, unique_by: %i[ currency date ]) }
      end
      rows.size
    end

    def self.fetch(url)
      response = Net::HTTP.start(url.host, url.port, use_ssl: true, open_timeout: 10, read_timeout: 30) do |http|
        http.get(url.request_uri)
      end
      raise Unavailable, "El BCE responde #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      response.body
    end

    def self.parse(xml)
      document = Nokogiri::XML(xml, &:strict).remove_namespaces!
      rows = document.xpath("//Cube[@time]").flat_map do |day|
        date = Date.iso8601(day["time"])
        day.xpath("Cube[@currency]").map { |cube| { currency: cube["currency"], date: date, rate: BigDecimal(cube["rate"].to_s) } }
      end
      raise InvalidFeed, "El fichero del BCE no trae ningún tipo" if rows.empty?

      wrong = rows.find { |row| !row[:currency].match?(/\A[A-Z]{3}\z/) || !row[:rate].finite? || !row[:rate].positive? }
      raise InvalidFeed, "Tipo no válido en el fichero del BCE: #{wrong}" if wrong

      rows
    rescue Nokogiri::XML::SyntaxError, ArgumentError => error
      raise InvalidFeed, "El fichero del BCE no se puede leer: #{error.message}"
    end
  end
end
