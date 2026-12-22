# Evolución del patrimonio para la gráfica (US-0509): los snapshots del hogar
# en su moneda base, dentro del rango, y su composición por clase. Dos consultas.
class NetWorth::History
  # Rangos en meses; "todo" no tiene límite
  RANGES = { "12" => 12, "24" => 24, "60" => 60, "todo" => nil }.freeze
  DEFAULT_RANGE = "24".freeze

  # composition: { "cash" => céntimos, … } con su signo, o nil si solo hay totales
  Point = Data.define(:date, :net_worth_cents, :composition)

  attr_reader :range, :currency, :points

  def initialize(household, range: nil, on: Date.current)
    @range = range.presence_in(RANGES.keys) || DEFAULT_RANGE
    @currency = household.base_currency
    @on = on
    @snapshots = household.net_worth_snapshots.where(currency: currency).order(:date).to_a
    @points = build_points
  end

  # El último snapshot anterior a hoy, aunque quede fuera del rango (US-0508)
  def previous
    @snapshots.reverse_each.find { |snapshot| snapshot.date < @on }
  end

  def any?
    @snapshots.any?
  end

  # Con menos de dos puntos no hay evolución que dibujar
  def short?
    points.size < 2
  end

  def composition?
    points.any?(&:composition)
  end

  private
    def build_points
      months = RANGES.fetch(range)
      from = months && @on.prev_month(months)
      visible = @snapshots.select { |snapshot| from.nil? || snapshot.date >= from }
      sums = NetWorthLine.where(net_worth_snapshot_id: visible.map(&:id)).group(:net_worth_snapshot_id, :classification).sum(:amount_cents)
        .each_with_object({}) { |((id, classification), cents), all| (all[id] ||= {})[classification] = cents }

      visible.map do |snapshot|
        composition = sums[snapshot.id]&.then { |by_class| NetWorth::CLASSIFICATIONS.index_with { |name| by_class.fetch(name, 0) } }
        Point.new(date: snapshot.date, net_worth_cents: snapshot.net_worth_cents, composition: composition)
      end
    end
end
