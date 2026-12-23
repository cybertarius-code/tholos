# Tipo de cambio del BCE (US-0606, ADR-0021): unidades de `currency` por 1 EUR.
#
# La conversión se calcula al consultar y no se guarda. Vale el tipo del día o,
# si no hay (fin de semana, festivo), el último anterior; sin ninguno no se
# convierte (nil), y quien llama aparta el importe y avisa: nunca cuenta como 0
# ni a la par. Se redondea cada importe al céntimo, con la mitad hacia arriba
# (en valor absoluto), y después se suma.
#
# Hay dos caminos que dan lo mismo al céntimo: Ruby (convert y converter) y SQL
# (join_sql con base_cents_sql o totals_sql), para sumar movimientos sin cargarlos.
class ExchangeRate < ApplicationRecord
  BASE = "EUR".freeze

  # Los importes se guardan en céntimos: por ahora solo monedas de dos decimales
  UNSUPPORTED = Money::Currency.all.reject { |currency| currency.subunit_to_unit == 100 }.map(&:iso_code).uniq.sort.freeze

  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validates :date, presence: true
  validates :rate, numericality: { greater_than: 0 }

  # Convierte varias monedas a `to` con los tipos de una fecha, ya cargados
  Converter = Data.define(:to, :rates) do
    # Céntimos en la moneda de destino, o nil si no hay tipo
    def convert(cents, from:)
      return cents if from == to
      return unless (rate = rates[from])

      (Rational(cents) / rate.to_r).round
    end

    def convertible?(currency)
      currency == to || rates.key?(currency)
    end
  end

  # Una consulta como mucho: ninguna si todo está ya en la moneda de destino
  def self.converter(currencies, on: Date.current, to: BASE)
    others = to == BASE ? currencies.uniq - [ BASE, *UNSUPPORTED ] : []
    return Converter.new(to: to, rates: {}) if others.empty?

    rates = where(currency: others, date: ..on).select("DISTINCT ON (currency) currency, rate").order(:currency, date: :desc)
    Converter.new(to: to, rates: rates.to_h { |row| [ row.currency, row.rate ] })
  end

  def self.convert(cents, from:, on: Date.current, to: BASE)
    converter([ from ], on: on, to: to).convert(cents, from: from)
  end

  # LEFT JOIN con el tipo de cada fila de `table` (columnas currency y date).
  # Las filas en euros no consultan los tipos.
  def self.join_sql(table = "transactions")
    <<~SQL.squish
      LEFT JOIN LATERAL (
        SELECT exchange_rates.rate FROM exchange_rates
        WHERE exchange_rates.currency = #{table}.currency AND exchange_rates.date <= #{table}.date
          AND #{table}.currency NOT IN (#{UNSUPPORTED.map { |code| connection.quote(code) }.join(", ")})
        ORDER BY exchange_rates.date DESC LIMIT 1
      ) fx ON #{table}.currency <> #{connection.quote(BASE)}
    SQL
  end

  # Céntimos de cada fila en la moneda base, con join_sql; NULL si no hay tipo.
  # Con otra base que el euro no se convierte nada: solo cuenta lo que ya está en ella.
  def self.base_cents_sql(base, table = "transactions")
    same = "WHEN #{table}.currency = #{connection.quote(base)} THEN #{table}.amount_cents"
    converted = "WHEN fx.rate IS NOT NULL THEN ROUND(#{table}.amount_cents::numeric(40, 20) / fx.rate)::bigint" if base == BASE
    "(CASE #{same} #{converted} END)"
  end

  # Tres sumas para un GROUP BY, con join_sql: lo convertido a la moneda base
  # (nil si ninguna fila tiene tipo), eso mismo en su moneda, y lo que queda
  # fuera por no tener tipo, también en su moneda
  def self.totals_sql(base, table = "transactions")
    converted = base_cents_sql(base, table)
    [ "SUM(#{converted})::bigint",
      "COALESCE(SUM(#{table}.amount_cents) FILTER (WHERE #{converted} IS NOT NULL), 0)::bigint",
      "COALESCE(SUM(#{table}.amount_cents) FILTER (WHERE #{converted} IS NULL), 0)::bigint" ].map { |sql| Arel.sql(sql) }
  end
end
