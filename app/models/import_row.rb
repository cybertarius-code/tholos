# Una fila de un extracto cargado (US-0113). Se corrige en sitio (fecha,
# importe y concepto) y se decide: omitir, una categoría de gasto o ingreso,
# una transferencia a/desde otra cuenta del hogar (US-0114) o "ya registrado",
# que enlaza la fila con un movimiento que ya existe sin crear otro.
# Su huella (import_ref) se calcula al cargar y no cambia al corregirla.
class ImportRow < ApplicationRecord
  include ConstraintViolationErrors

  belongs_to :import
  belongs_to :category, optional: true
  belongs_to :counter_account, class_name: "Account", optional: true
  belongs_to :matched_transaction, class_name: "Transaction", optional: true
  # La regla que ha propuesto la decisión (US-0604), con su beneficiario en payee
  belongs_to :categorization_rule, optional: true

  # Margen de fechas para "ya registrado"
  MATCH_WINDOW = 7

  # duplicate: su huella ya está en un movimiento; before_cutoff: fecha igual o
  # anterior al saldo inicial de la cuenta. Las dos se omiten y no se pueden cambiar.
  # recorded, transfer y rule: la decisión la ha propuesto Tholos (US-0603) y se
  # puede cambiar; entonces vuelve a none.
  enum :proposal, %w[ none duplicate before_cutoff recorded transfer rule ].index_with(&:itself),
    prefix: true, default: :none, validate: true
  LOCKED_PROPOSALS = %w[ duplicate before_cutoff ].freeze
  # Lo que rellena una propuesta, con su tipo en la BD
  PROPOSED_COLUMNS = { proposal: "varchar", category_id: "bigint", counter_account_id: "bigint",
                       counter_amount_cents: "bigint", matched_transaction_id: "bigint",
                       categorization_rule_id: "bigint", payee: "varchar" }.freeze

  constraint_error "import_rows_una_decision", :decision, :invalid

  before_validation :drop_unneeded_counter_amount
  before_validation :drop_rule_payee, on: :update, if: :concept_changed?

  validates :date, :concept, presence: true
  validate :amount_is_valid
  validate :category_is_valid, if: :category_id_changed?
  validate :counter_account_is_valid, if: :counter_account_id_changed?
  validate :counter_amount_is_valid, if: :cross_currency_transfer?
  validate :matched_transaction_is_valid, if: -> { matched_transaction_id && (matched_transaction_id_changed? || amount_cents_changed? || date_changed?) }

  scope :undecided, -> { where(skipped: false, category_id: nil, counter_account_id: nil, matched_transaction_id: nil) }

  # Huella: SHA256(cuenta | fecha | importe | concepto normalizado | saldo). Si el
  # banco no da el saldo, en su lugar va el número de aparición ("n1", "n2"…).
  def self.fingerprint(account_id:, date:, amount_cents:, concept:, balance_cents: nil, occurrence: nil)
    last = balance_cents || "n#{occurrence}"
    Digest::SHA256.hexdigest([ account_id, date.iso8601, amount_cents, normalize_concept(concept), last ].join("|"))
  end

  def self.normalize_concept(concept)
    concept.to_s.squish.upcase
  end

  # Guarda las propuestas de muchas filas en una sola consulta:
  # { id => { proposal: "transfer", counter_account_id: 3 } }. Lo que no se
  # indica queda vacío.
  # `update` y no `exec_update`: este último no vacía la caché de consultas, y lo
  # que se lea después en la misma petición saldría sin las propuestas.
  def self.apply_proposals(changes)
    return if changes.empty?

    records = changes.map { |id, values| { id: id, **values } }
    assignments = PROPOSED_COLUMNS.keys.map { |column| "#{column} = proposed.#{column}" }.join(", ")
    definition = PROPOSED_COLUMNS.map { |column, type| "#{column} #{type}" }.join(", ")
    connection.update(sanitize_sql_array([ <<~SQL.squish, records.to_json ]), "Import proposals")
      UPDATE import_rows SET #{assignments}, updated_at = CURRENT_TIMESTAMP
      FROM jsonb_to_recordset(CAST(? AS jsonb)) AS proposed(id bigint, #{definition})
      WHERE import_rows.id = proposed.id
    SQL
  end

  # Recuento de la revisión, en una consulta
  def self.summary(import_id)
    decided = "(skipped OR num_nonnulls(category_id, counter_account_id, matched_transaction_id) > 0)"
    total, undecided, proposed = where(import_id: import_id).pick(
      Arel.sql("COUNT(*)"), Arel.sql("COUNT(*) FILTER (WHERE NOT #{decided})"),
      Arel.sql("COUNT(*) FILTER (WHERE #{decided} AND proposal IN ('recorded', 'transfer', 'rule'))")
    )
    { total: total, undecided: undecided, proposed: proposed }
  end

  # Tal como vino del banco: nadie ha corregido su fecha, importe ni concepto
  def original?
    import_ref == self.class.fingerprint(account_id: import.account_id, date: date, amount_cents: amount_cents,
                                         concept: concept, balance_cents: balance_cents, occurrence: occurrence)
  end

  def locked?
    LOCKED_PROPOSALS.include?(proposal) || import.confirmed?
  end

  # Tholos puede proponer su decisión: no la ha tomado el usuario. Una regla
  # (US-0604) cede ante "ya registrado" y ante una transferencia.
  def proposable?
    !LOCKED_PROPOSALS.include?(proposal) && (undecided? || proposal_rule?)
  end

  # La decisión vigente es la que propuso Tholos
  def proposed?
    !undecided? && !proposal_none? && !LOCKED_PROPOSALS.include?(proposal)
  end

  def undecided?
    !skipped? && category_id.nil? && counter_account_id.nil? && matched_transaction_id.nil?
  end

  def transfer?
    counter_account_id.present?
  end

  def already_recorded?
    matched_transaction_id.present?
  end

  # Valor del desplegable de decisión: "skip", el id de la categoría,
  # "transfer:<cuenta>", "recorded:<movimiento>" o "" (sin decidir)
  def decision
    if skipped? then "skip"
    elsif transfer? then "transfer:#{counter_account_id}"
    elsif already_recorded? then "recorded:#{matched_transaction_id}"
    else category_id.to_s
    end
  end

  def decision=(value)
    assign_attributes(proposal: "none", categorization_rule_id: nil, payee: nil) if value.to_s != decision
    kind, id = value.to_s.split(":", 2)
    self.skipped = kind == "skip"
    self.counter_account_id = (id.presence if kind == "transfer")
    self.matched_transaction_id = (id.presence if kind == "recorded")
    self.category_id = (kind.presence if id.nil? && !skipped?)
  end

  # Importe con signo, con coma decimal ("-2,40")
  def amount_input
    return @amount_input if defined?(@amount_input)
    return if amount_cents.nil?

    format("%.2f", amount_cents.to_d / 100).tr(".", ",")
  end

  def amount_input=(value)
    @amount_input = value.to_s.strip
    amount = Transaction.parse_amount_input(@amount_input)
    self.amount_cents = (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount
  end

  # Transferencia con una cuenta de otra moneda (US-0611): hace falta el
  # importe en esa cuenta, que el extracto no trae
  def cross_currency_transfer?
    return false unless transfer?

    candidate, imported = transfer_accounts.values_at(counter_account_id, import.account_id)
    candidate.present? && imported.present? && candidate.currency != imported.currency
  end

  # Importe en la otra cuenta, siempre en positivo: el signo lo da la fila
  def counter_amount_input
    return @counter_amount_input if defined?(@counter_amount_input)

    format("%.2f", counter_amount_cents.to_d / 100).tr(".", ",") if counter_amount_cents
  end

  def counter_amount_input=(value)
    @counter_amount_input = value.to_s.strip
    amount = Transaction.parse_amount_input(@counter_amount_input)
    self.counter_amount_cents = ((amount.abs * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount)
  end

  # Para los mensajes de error, que leen el atributo
  def amount
    amount_cents
  end

  def counter_amount
    counter_amount_cents
  end

  private
    # La importada y la de la transferencia, por id
    def transfer_accounts
      ids = [ counter_account_id, import.account_id ]
      return @transfer_accounts if @transfer_accounts && @transfer_accounts_ids == ids

      @transfer_accounts_ids = ids
      @transfer_accounts = Account.where(id: ids, household_id: import.household_id).index_by(&:id)
    end

    def drop_unneeded_counter_amount
      self.counter_amount_cents = nil unless cross_currency_transfer?
    end

    # Un concepto corregido a mano manda sobre el beneficiario de la regla
    def drop_rule_payee
      self.payee = nil
    end

    def counter_amount_is_valid
      if counter_amount_cents.nil?
        errors.add(:counter_amount, @counter_amount_input.present? ? :not_a_number : :blank)
      elsif !counter_amount_cents.positive?
        errors.add(:counter_amount, :must_be_positive)
      end
    end

    def amount_is_valid
      if defined?(@amount_input) && Transaction.parse_amount_input(@amount_input).nil?
        errors.add(:amount, @amount_input.blank? ? :blank : :not_a_number)
      elsif amount_cents.to_i.zero?
        errors.add(:amount, :cannot_be_zero)
      end
    end

    def category_is_valid
      return if category_id.nil?

      candidate = Category.find_by(id: category_id)
      if candidate.nil? || candidate.household_id != import.household_id
        errors.add(:category_id, :invalid)
      elsif candidate.archived?
        errors.add(:category_id, :archived)
      end
    end

    # Activa, del hogar y distinta de la importada
    def counter_account_is_valid
      return if counter_account_id.nil?

      candidate = transfer_accounts[counter_account_id]
      if candidate.nil? || candidate.id == import.account_id
        errors.add(:counter_account_id, :invalid)
      elsif candidate.closed?
        errors.add(:counter_account_id, :closed)
      end
    end

    # De la cuenta importada, mismo importe, sin huella y a ± MATCH_WINDOW días
    def matched_transaction_is_valid
      candidate = Transaction.find_by(id: matched_transaction_id, household_id: import.household_id)
      if candidate.nil? || candidate.account_id != import.account_id || candidate.import_ref.present?
        errors.add(:matched_transaction_id, :invalid)
      elsif candidate.amount_cents != amount_cents || date.nil? || (candidate.date - date).abs > MATCH_WINDOW
        errors.add(:matched_transaction_id, :mismatch)
      end
    end
end
