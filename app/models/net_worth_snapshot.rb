# Patrimonio guardado en una fecha (PRD-F5 §5, US-0508): uno por hogar y día.
# - auto: el cierre de cada mes (NetWorth::SnapshotJob). No pisa uno existente.
# - manual: "Registrar patrimonio" (el de hoy, con desglose; sustituye al que
#   hubiera) o un mes pasado con solo los totales (histórico de Notion).
# Activos y pasivos van en positivo; el neto es su diferencia (lo exige la BD).
class NetWorthSnapshot < ApplicationRecord
  include ConstraintViolationErrors

  SOURCES = %w[ auto manual ].freeze

  belongs_to :household
  has_many :lines, class_name: "NetWorthLine", dependent: :delete_all, inverse_of: :snapshot

  enum :source, SOURCES.index_with(&:itself), validate: true

  constraint_error "index_net_worth_snapshots_on_household_id_and_date", :date, :taken

  validates :date, presence: true
  validate :date_not_in_the_future
  validate :totals_are_valid

  before_validation :apply_inputs
  before_validation :set_net_worth

  scope :recent_first, -> { order(date: :desc) }

  # Guarda el patrimonio de la fecha con su desglose. Si ya hay uno, `auto` lo
  # deja como está y `manual` lo sustituye. El bloqueo del hogar evita que dos
  # peticiones a la vez choquen.
  def self.capture!(household, source:, on: Date.current)
    household.with_lock do
      snapshot = find_or_initialize_by(household_id: household.id, date: on)
      next snapshot if snapshot.persisted? && source.to_s == "auto"

      snapshot.source = source
      snapshot.write!(NetWorth.calculate(household, on: on))
    end
  end

  # Un snapshot de solo totales, sin guardar. El que ya hubiera en esa fecha se
  # corrige si también es de solo totales; si tiene desglose, no se pisa: al
  # guardar, la fecha sale como ocupada.
  def self.for_totals(household, attributes)
    snapshot = new(attributes.merge(household_id: household.id, currency: household.base_currency, source: "manual"))
    existing = manual.where.missing(:lines).find_by(household_id: household.id, date: snapshot.date)
    return snapshot unless existing

    existing.tap { |record| record.assign_attributes(attributes) }
  end

  # Vuelve a calcular el desglose en su fecha (conciliaciones tardías, PRD §10)
  def recalculate!
    household = Household.find(household_id)
    household.with_lock { write!(NetWorth.calculate(household, on: date)) }
  end

  def write!(calculation)
    transaction do
      update!(currency: calculation.currency, assets_cents: calculation.assets_cents, liabilities_cents: calculation.liabilities_cents)
      NetWorthLine.where(net_worth_snapshot_id: id).delete_all
      rows = calculation.lines.map do |line|
        { net_worth_snapshot_id: id, item_type: line.item.class.name, item_id: line.item.id, label: line.label,
          classification: line.classification, amount_cents: line.amount_cents }
      end
      NetWorthLine.insert_all!(rows) if rows.any?
    end
    self
  end

  # Los usan los mensajes de error de :assets y :liabilities
  def assets
    assets_cents
  end

  def liabilities
    liabilities_cents
  end

  # Totales del formulario, en positivo y con coma decimal
  %i[ assets liabilities ].each do |name|
    define_method(:"#{name}_input=") { |value| instance_variable_set(:"@#{name}_input", value.to_s.strip) }
    define_method(:"#{name}_input") do
      next instance_variable_get(:"@#{name}_input") if instance_variable_defined?(:"@#{name}_input")

      cents = public_send(:"#{name}_cents")
      format("%.2f", cents.to_d / 100).tr(".", ",") if cents
    end
  end

  private
    # Pasivos en blanco = sin deudas
    def apply_inputs
      self.assets_cents = cents_from(@assets_input) if defined?(@assets_input)
      self.liabilities_cents = @liabilities_input.blank? ? 0 : cents_from(@liabilities_input) if defined?(@liabilities_input)
    end

    def cents_from(text)
      amount = Transaction.parse_amount_input(text)
      (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount
    end

    def set_net_worth
      self.net_worth_cents = assets_cents - liabilities_cents if assets_cents && liabilities_cents
    end

    def date_not_in_the_future
      errors.add(:date, :in_the_future) if date && date > Date.current
    end

    def totals_are_valid
      { assets: [ assets_cents, @assets_input ], liabilities: [ liabilities_cents, @liabilities_input ] }.each do |name, (cents, input)|
        if cents.nil?
          errors.add(name, input.present? ? :not_a_number : :blank)
        elsif cents.negative?
          errors.add(name, :negative)
        end
      end
    end
end
