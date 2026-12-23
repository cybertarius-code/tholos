module Imports
  # Segundo paso de ADR-0017, en una sola transacción; si una fila falla no se
  # crea nada y queda señalada. Por fila:
  # - con categoría: un movimiento, a través de Transaction (sin bulk);
  # - transferencia (US-0114): Transfer.record!; la huella va al lado de la
  #   cuenta importada y el otro lado queda sin huella, para enlazarlo al
  #   importar el extracto de la otra cuenta;
  # - ya registrado (US-0114): no crea nada; el movimiento enlazado recibe la
  #   huella, así que al reimportar el extracto la fila sale duplicada.
  class Commit
    Result = Data.define(:created, :linked, :undecided_lines, :failed_line) do
      def success? = undecided_lines.empty? && failed_line.nil?
    end

    def self.call(...) = new(...).call

    def initialize(import)
      @import = import
    end

    def call
      @account = Account.find(@import.account_id)
      @created = @linked = 0
      @counter_legs = []
      undecided = []
      failed_row = message = nil

      ActiveRecord::Base.transaction do
        # Dos confirmaciones a la vez: la segunda espera y ve la importación ya
        # confirmada o, si es el extracto de la otra cuenta de una transferencia,
        # su fila ya enlazada (US-0603). Por eso las filas se leen después.
        @import.lock!
        household
        raise ActiveRecord::Rollback if @import.confirmed?

        rows = ImportRow.where(import_id: @import.id).includes(:category).order(:line).to_a
        undecided = rows.select(&:undecided?).map(&:line)
        raise ActiveRecord::Rollback if undecided.any?

        rows.reject(&:skipped?).each do |row|
          next unless (message = apply_row(row))

          failed_row = row
          raise ActiveRecord::Rollback
        end

        ImportRow.where(import_id: @import.id).where.not(commit_error: nil).update_all(commit_error: nil)
        @import.update!(status: :confirmed, confirmed_at: Time.current)
        SettleTransfers.call(@import, @counter_legs)
      end

      mark_failed(failed_row, message) if failed_row
      @created = @linked = 0 if failed_row
      Result.new(created: @created, linked: @linked, undecided_lines: undecided, failed_line: failed_row&.line)
    end

    private
      # Solo la fila que ha fallado queda señalada
      def mark_failed(row, message)
        ImportRow.where(import_id: @import.id).where.not(commit_error: nil).update_all(commit_error: nil)
        row.update_column(:commit_error, message)
      end

      # Devuelve el motivo si la fila no se puede aplicar
      def apply_row(row)
        if row.transfer? then record_transfer(row)
        elsif row.already_recorded? then link(row)
        else create_movement(row)
        end
      rescue ActiveRecord::RecordInvalid => error
        error.record.errors.full_messages.to_sentence
      rescue ActiveRecord::RecordNotUnique
        I18n.t("imports.commits.errors.already_linked")
      end

      def create_movement(row)
        movement = Transaction.new(household_id: @import.household_id, account: @account, category: row.category,
                                   amount_cents: row.amount_cents, date: row.date, payee: row.payee || row.concept,
                                   status: :cleared, import_ref: row.import_ref)
        return movement.errors.full_messages.to_sentence unless movement.save

        @created += 1
        nil
      end

      # El signo de la fila da la dirección: negativo, "transferencia a"
      def record_transfer(row)
        counter = Account.find_by(id: row.counter_account_id, household_id: @import.household_id)
        # Lo que se mueve en la otra cuenta: lo mismo, o su importe si es de otra moneda (US-0611)
        here = row.amount_cents.abs
        there = counter && counter.currency != @account.currency ? row.counter_amount_cents : here
        from, to, sent, received = row.amount_cents.negative? ? [ @account, counter, here, there ] : [ counter, @account, there, here ]
        transfer = Transfer.record!(household: household, from: from, to: to, amount_cents: sent, to_amount_cents: received,
                                    date: row.date, notes: row.concept)
        leg = row.amount_cents.negative? ? transfer.outflow : transfer.inflow
        leg.update!(import_ref: row.import_ref)
        @counter_legs << [ transfer.counterpart_of(leg), row.bank_reference ]
        @created += 2
        nil
      end

      def household
        @household ||= Household.lock.find(@import.household_id)
      end

      # Solo si sigue sin huella: dos filas no pueden enlazar el mismo movimiento.
      # Un programado que llega en el extracto queda conciliado (US-0204), con
      # los dos lados si es una transferencia.
      def link(row)
        updated = Transaction.where(id: row.matched_transaction_id, account_id: @account.id, import_ref: nil)
          .update_all(import_ref: row.import_ref, updated_at: Time.current)
        return I18n.t("imports.commits.errors.already_linked") if updated.zero?

        matched = Transaction.where(id: row.matched_transaction_id)
        Transaction.where(id: matched.select(:id)).or(Transaction.where(transfer_id: matched.select(:transfer_id)))
          .where(status: "scheduled").update_all(status: "cleared", updated_at: Time.current)

        @linked += 1
        nil
      end
  end
end
