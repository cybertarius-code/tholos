module Imports
  # Regla que se ofrece al decidir una fila a mano (US-0605), sin guardarla:
  # "contiene FARMACIA SOL → Salud". nil si no hay nada que ofrecer.
  #
  # Se crea antes de guardar la fila, porque el patrón sale del concepto del
  # banco, y el usuario puede corregirlo a la vez que decide:
  #
  #   suggestion = Imports::RuleSuggestion.new(row)
  #   row.update(...) && suggestion.rule
  class RuleSuggestion
    def initialize(row)
      @row = row
      @decision = row.decision
      # Un concepto ya corregido antes no se parece al del próximo extracto
      @concept = row.concept if row.original?
    end

    def rule
      return unless @concept && decided_by_hand? && !covered?

      pattern = BankStatements::Sabadell.suggested_pattern(@concept)
      return if pattern.blank?

      rule = CategorizationRule.new(household_id: @row.import.household_id, pattern: pattern, target: @row.decision,
                                    payee: (@row.concept if @row.category_id && @row.concept != @concept))
      rule if rule.valid?
    end

    private
      # Una regla no puede proponer una transferencia entre monedas: falta un importe
      def decided_by_hand?
        @row.proposal_none? && @row.decision != @decision &&
          (@row.category_id.present? || (@row.transfer? && @row.counter_amount_cents.nil?))
      end

      def covered?
        CategorizationRule.where(household_id: @row.import.household_id).enabled.any? do |rule|
          rule.matches?(concept: @concept, amount_cents: @row.amount_cents, account_id: @row.import.account_id)
        end
      end
  end
end
