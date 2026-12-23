module Imports
  # Propone qué es cada fila de un extracto cargado (US-0603). Solo rellena su
  # decisión: nada se crea hasta confirmar (ADR-0017). En este orden:
  #
  # 1. Ya registrado: un movimiento de la cuenta con el mismo importe, sin
  #    huella y a ± 7 días.
  # 2. Transferencia: el otro lado está en otro extracto sin confirmar. Primero
  #    por la referencia del banco, que coincide en los dos y sirve también entre
  #    monedas; si no, por importe opuesto y ± 2 días.
  #
  # 3. Reglas de categorización (US-0604): la primera que encaja.
  #
  # Con varios candidatos no se propone nada. Lo que ha decidido el usuario no se
  # toca. Trabaja en memoria: las consultas no crecen con las filas. Devuelve los
  # id de las filas propuestas.
  class Propose
    TRANSFER_WINDOW = 2

    def self.call(...) = new(...).call

    def initialize(import)
      @import = import
      @changes = {}
    end

    def call
      @account = Account.find(@import.account_id)
      @all = ImportRow.where(import_id: @import.id).order(:line).to_a
      rows = @all.select(&:proposable?)
      return [] if rows.empty?

      rows = propose_recorded(rows)
      rows = propose_transfers(rows)
      propose_by_rules(rows)
      ImportRow.apply_proposals(@changes)
      @changes.keys
    end

    private
      # Devuelve las filas que siguen adelante: sin ningún candidato
      def propose_recorded(rows)
        candidates = recorded_candidates(rows).group_by(&:amount_cents)
        options = rows.index_with do |row|
          candidates.fetch(row.amount_cents, []).select { |movement| near?(movement, row, ImportRow::MATCH_WINDOW) }
        end
        unique_pairs(options).each { |row, movement| propose(row, "recorded", matched_transaction_id: movement.id) }
        rows.select { |row| options[row].empty? }
      end

      def recorded_candidates(rows)
        Transaction.where(household_id: @import.household_id, account_id: @account.id, import_ref: nil)
          .where(amount_cents: rows.map(&:amount_cents).uniq, date: date_range(rows, ImportRow::MATCH_WINDOW))
          .where.not(id: @all.filter_map(&:matched_transaction_id)).to_a
      end

      # Devuelve las que siguen adelante, como propose_recorded
      def propose_transfers(rows)
        return rows if rows.empty?

        others = other_statement_rows(rows)
        return rows if others.empty?

        paired = pair_by_reference(rows, others)
        pair_by_amount(rows - paired.keys, others - paired.values)
      end

      # Solo filas sin decidir. Una regla hacia una cuenta de otra moneda también
      # cuenta como la primera, pero deja la fila sin decidir: falta el importe
      # de llegada (US-0611).
      def propose_by_rules(rows)
        rows = rows.select(&:undecided?)
        return if rows.empty?

        rules = CategorizationRule.where(household_id: @import.household_id).enabled.ordered.to_a
        return if rules.empty?

        currencies = Account.where(id: rules.filter_map(&:counter_account_id)).pluck(:id, :currency).to_h
        rows.each do |row|
          rule = rules.find { |candidate| candidate.matches?(concept: row.concept, amount_cents: row.amount_cents, account_id: @account.id) }
          next if rule.nil? || (rule.counter_account_id && currencies[rule.counter_account_id] != @account.currency)

          propose(row, "rule", category_id: rule.category_id, counter_account_id: rule.counter_account_id,
                               categorization_rule_id: rule.id, payee: rule.payee)
        end
      end

      # Filas de los demás extractos sin confirmar, de cuentas abiertas. El mismo
      # extracto puede estar cargado dos veces: vale la copia más reciente.
      def other_statement_rows(rows)
        ImportRow.joins(import: :account)
          .where(imports: { household_id: @import.household_id, status: "staged" }, accounts: { status: "open" })
          .where.not(imports: { account_id: @account.id })
          .where.not(proposal: ImportRow::LOCKED_PROPOSALS)
          .where(date: date_range(rows, ImportRow::MATCH_WINDOW))
          .where.not(import_ref: Transaction.where.not(import_ref: nil).select(:import_ref))
          .select("import_rows.*", "imports.account_id AS statement_account_id", "accounts.currency AS statement_currency")
          .order(:id).index_by(&:import_ref).values
      end

      # La comisión lleva la misma referencia que su transferencia (SPK-0008 §1):
      # la transferencia es la fila de mayor importe de cada lado.
      def pair_by_reference(rows, others)
        mine = @all.select(&:bank_reference).group_by { |row| [ row.bank_reference, row.amount_cents.positive? ] }
        theirs = others.select(&:bank_reference).group_by { |row| [ row.bank_reference, row.amount_cents.positive? ] }

        mine.each_with_object({}) do |((reference, positive), group), paired|
          row = largest(group)
          other = largest(theirs.fetch([ reference, !positive ], []))
          next unless row && other && rows.include?(row) && pairable?(other) && near?(row, other, ImportRow::MATCH_WINDOW)
          next if same_currency?(other) && row.amount_cents != -other.amount_cents

          propose_pair(row, other)
          paired[row] = other
        end
      end

      def pair_by_amount(rows, others)
        candidates = others.select { |other| same_currency?(other) && pairable?(other) }.group_by(&:amount_cents)
        options = rows.index_with do |row|
          candidates.fetch(-row.amount_cents, []).select { |other| near?(row, other, TRANSFER_WINDOW) }
        end
        unique_pairs(options).each { |row, other| propose_pair(row, other) }
        rows.select { |row| options[row].empty? }
      end

      # Los dos lados quedan propuestos. El otro no cambia si el usuario ya lo
      # había decidido como transferencia con esta cuenta.
      def propose_pair(row, other)
        crossed = !same_currency?(other)
        propose(row, "transfer", counter_account_id: other.statement_account_id,
                                 counter_amount_cents: (other.amount_cents.abs if crossed))
        return unless other.proposable?

        propose(other, "transfer", counter_account_id: @account.id, counter_amount_cents: (row.amount_cents.abs if crossed))
      end

      def propose(row, proposal, **decision)
        @changes[row.id] = { proposal: proposal, **decision }
      end

      # Parejas en las que cada uno es el único candidato del otro
      def unique_pairs(options)
        claims = options.values.flatten.tally
        options.filter_map { |row, found| [ row, found.first ] if found.one? && claims[found.first] == 1 }
      end

      def pairable?(other)
        other.proposable? || other.counter_account_id == @account.id
      end

      def same_currency?(other)
        other.statement_currency == @account.currency
      end

      def largest(rows)
        first, second = rows.max_by(2) { |row| row.amount_cents.abs }
        first unless second && second.amount_cents.abs == first.amount_cents.abs
      end

      def near?(one, other, days)
        (one.date - other.date).abs <= days
      end

      def date_range(rows, days)
        first, last = rows.map(&:date).minmax
        (first - days)..(last + days)
      end
  end
end
