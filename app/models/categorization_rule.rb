# Regla de categorización (US-0604): si el concepto de una fila importada
# contiene un texto, o empieza por él, propone su categoría (y un beneficiario
# legible) o una transferencia con otra cuenta. Se aplica solo la primera de la
# lista que encaja, y nunca a movimientos que ya existen.
#
# El patrón es texto literal: "%", "_" y "*" se buscan tal cual. Se compara sin
# mayúsculas, tildes ni espacios repetidos.
class CategorizationRule < ApplicationRecord
  include ConstraintViolationErrors

  TRIAL_DAYS = 90

  belongs_to :household
  # Solo para filas de esta cuenta
  belongs_to :account, optional: true
  belongs_to :category, optional: true
  belongs_to :counter_account, class_name: "Account", optional: true

  enum :match, { contains: "contains", starts_with: "starts_with" }, prefix: true, default: :contains, validate: true
  enum :direction, { in: "in", out: "out" }, prefix: true, validate: { allow_nil: true }

  constraint_error "categorization_rules_un_destino", :target, :blank
  constraint_error "categorization_rules_account_household_fk", :account_id, :invalid
  constraint_error "categorization_rules_category_household_fk", :target, :invalid
  constraint_error "categorization_rules_counter_account_household_fk", :target, :invalid

  normalizes :pattern, with: ->(pattern) { pattern.squish }
  normalizes :payee, with: ->(payee) { payee.squish.presence }
  normalizes :direction, with: ->(direction) { direction.presence }

  before_validation :drop_payee_of_transfer
  before_create :append_to_list

  validates :pattern, presence: true, length: { maximum: 140 }
  validates :payee, length: { maximum: 120 }
  validate :pattern_has_text
  validate :amounts_are_valid
  validate :account_is_valid
  validate :target_is_valid

  scope :ordered, -> { order(:position, :id) }
  scope :enabled, -> { where(enabled: true) }

  def self.normalize(text)
    text.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").upcase.squish
  end

  # Archivar una categoría o cerrar una cuenta apaga sus reglas; no vuelven a
  # encenderse solas
  def self.disable_for(category_ids: [], account_ids: [])
    rules = where(category_id: category_ids).or(where(account_id: account_ids)).or(where(counter_account_id: account_ids))
    rules.enabled.update_all(enabled: false, updated_at: Time.current)
  end

  def matches?(concept:, amount_cents:, account_id:)
    return false if self.account_id && self.account_id != account_id
    return false if counter_account_id == account_id # una transferencia a la propia cuenta
    return false if direction_in? && !amount_cents.positive?
    return false if direction_out? && !amount_cents.negative?
    return false if min_cents && amount_cents.abs < min_cents
    return false if max_cents && amount_cents.abs > max_cents

    text = self.class.normalize(concept)
    match_starts_with? ? text.start_with?(normalized_pattern) : text.include?(normalized_pattern)
  end

  # "Probar": movimientos de los últimos 90 días que encajan, sin cambiar nada.
  # De los importados se mira el concepto del banco, no el beneficiario que
  # dejó una regla. Devuelve [[movimiento, concepto], ...].
  def trial
    movements = Transaction.where(household_id: household_id, trade: false, adjustment: false, date: TRIAL_DAYS.days.ago.to_date..)
      .actual.recent_first.to_a
    concepts = ImportRow.joins(:import).where(imports: { household_id: household_id, status: "confirmed" })
      .where(import_ref: movements.filter_map(&:import_ref)).pluck(:import_ref, :concept).to_h

    movements.filter_map do |movement|
      concept = concepts[movement.import_ref] || movement.payee.presence || movement.notes.to_s
      [ movement, concept ] if matches?(concept: concept, amount_cents: movement.amount_cents, account_id: movement.account_id)
    end
  end

  # Destino en el formulario: el id de la categoría o "transfer:<cuenta>",
  # como la decisión de una fila (ImportRow#decision)
  def target
    counter_account_id ? "transfer:#{counter_account_id}" : category_id.to_s
  end

  def target=(value)
    kind, id = value.to_s.split(":", 2)
    self.counter_account_id = (id.presence if kind == "transfer")
    self.category_id = (kind.presence if id.nil?)
  end

  %w[ min max ].each do |limit|
    define_method("#{limit}_input") do
      inputs.fetch(limit) do
        cents = public_send("#{limit}_cents")
        format("%.2f", cents.to_d / 100).tr(".", ",") if cents
      end
    end

    define_method("#{limit}_input=") do |value|
      inputs[limit] = value.to_s.strip
      amount = Transaction.parse_amount_input(value)
      public_send("#{limit}_cents=", amount && (amount.abs * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i)
    end
  end

  # Sube o baja en la lista: la primera que encaja es la que se aplica
  def move!(direction)
    transaction do
      ids = CategorizationRule.where(household_id: household_id).ordered.lock.ids
      index = ids.index(id)
      target = direction.to_s == "up" ? index - 1 : index + 1
      next false if target.negative? || target >= ids.size

      ids[index], ids[target] = ids[target], ids[index]
      ids.each_with_index { |rule_id, position| CategorizationRule.where(id: rule_id).update_all(position: position) }
      true
    end
  end

  private
    def inputs
      @inputs ||= {}
    end

    def normalized_pattern
      return @normalized_pattern if @normalized_from == pattern

      @normalized_from = pattern
      @normalized_pattern = self.class.normalize(pattern)
    end

    def drop_payee_of_transfer
      self.payee = nil if counter_account_id
    end

    def append_to_list
      self.position = (CategorizationRule.where(household_id: household_id).maximum(:position) || -1) + 1
    end

    # Un patrón que se queda vacío al normalizar encajaría con todo
    def pattern_has_text
      errors.add(:pattern, :invalid) if pattern.present? && normalized_pattern.blank?
    end

    def amounts_are_valid
      %w[ min max ].each do |limit|
        errors.add("#{limit}_input", :not_a_number) if inputs[limit].present? && public_send("#{limit}_cents").nil?
      end
      errors.add(:max_input, :less_than_min) if min_cents && max_cents && max_cents < min_cents
    end

    # Sin pasar por las asociaciones: con strict_loading no se cargan perezosamente
    def account_is_valid
      return if account_id.nil?

      candidate = Account.find_by(id: account_id, household_id: household_id)
      if candidate.nil?
        errors.add(:account_id, :invalid)
      elsif candidate.closed? && enabled?
        errors.add(:account_id, :closed)
      end
    end

    # Del hogar y, si la regla está activada, una categoría sin archivar o una
    # cuenta abierta
    def target_is_valid
      if counter_account_id
        candidate = Account.find_by(id: counter_account_id, household_id: household_id)
        return errors.add(:target, :invalid) if candidate.nil?

        errors.add(:target, :closed) if candidate.closed? && enabled?
        errors.add(:target, :same_account) if counter_account_id == account_id
      elsif category_id
        candidate = Category.find_by(id: category_id, household_id: household_id)
        return errors.add(:target, :invalid) if candidate.nil?

        errors.add(:target, :archived) if candidate.archived? && enabled?
      else
        errors.add(:target, :blank)
      end
    end
end
