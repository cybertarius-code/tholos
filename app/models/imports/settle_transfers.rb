module Imports
  # Al confirmar un extracto se crean transferencias con sus dos lados (US-0603).
  # Si el extracto de la otra cuenta está cargado y sin confirmar, su fila ya no
  # debe crear la transferencia otra vez: pasa a "ya registrado".
  #
  #   legs: [[lado de la otra cuenta, referencia del banco], ...]
  class SettleTransfers
    def self.call(...) = new(...).call

    def initialize(import, legs)
      @import = import
      @legs = legs
      @changes = {}
    end

    def call
      return if @legs.empty?

      pending = pending_rows
      @legs.sort_by { |leg, _| leg.date }.each do |leg, reference|
        copies = closest(pending, leg, reference)
        next unless copies

        pending.delete(copies)
        copies.each { |row| @changes[row.id] = { proposal: "recorded", matched_transaction_id: leg.id } }
      end
      release_mismatched(pending)
      ImportRow.apply_proposals(@changes)

      # Las filas sin decidir de esos extractos también pueden ser ya la
      # transferencia recién creada
      staged_imports.each { |import| Propose.call(import) }
    end

    private
      def staged_imports
        Import.staged.where(household_id: @import.household_id, account_id: @legs.map { |leg, _| leg.account_id }.uniq)
      end

      # Filas decididas como transferencia con la cuenta confirmada, agrupadas por
      # huella: el mismo extracto puede estar cargado más de una vez
      def pending_rows
        ImportRow.joins(:import).where(import_id: staged_imports.select(:id), counter_account_id: @import.account_id)
          .select("import_rows.*", "imports.account_id AS statement_account_id").order(:date, :line)
          .group_by(&:import_ref).values
      end

      # Entre transferencias iguales da lo mismo cuál es cuál: vale la más cercana
      def closest(pending, leg, reference)
        candidates = pending.select do |(row)|
          row.statement_account_id == leg.account_id && row.amount_cents == leg.amount_cents &&
            distance(row, leg) <= (same_reference?(row, reference) ? ImportRow::MATCH_WINDOW : Propose::TRANSFER_WINDOW)
        end
        candidates.min_by { |(row)| [ same_reference?(row, reference) ? 0 : 1, distance(row, leg) ] }
      end

      # La misma transferencia según el banco, pero con otro importe en este lado
      # (entre monedas, mal escrito a mano): queda sin decidir en vez de duplicarse
      def release_mismatched(pending)
        references = @legs.filter_map(&:last)
        pending.each do |copies|
          next unless references.include?(copies.first.bank_reference)

          copies.each { |row| @changes[row.id] = { proposal: "none" } }
        end
      end

      def same_reference?(row, reference)
        reference.present? && row.bank_reference == reference
      end

      def distance(row, leg)
        (row.date - leg.date).abs
      end
  end
end
