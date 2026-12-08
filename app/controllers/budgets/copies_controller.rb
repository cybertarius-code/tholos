module Budgets
  # "Copiar del mes anterior" (US-0302): crea el presupuesto del mes si falta y
  # copia las partidas del anterior más reciente, sin duplicar las que ya hay.
  class CopiesController < ApplicationController
    def create
      month = Budget.parse_month(params[:budget_month]) || raise(ActiveRecord::RecordNotFound)
      budget = Current.household.budgets.create_or_find_by!(month: month)
      result = budget.copy_from_previous!

      redirect_to budget_path(budget), **messages(result)
    end

    private
      def messages(result)
        return { info: t("budgets.copies.create.no_previous") } unless result.source

        source = l(result.source.month, format: :month_year)
        flashes = { success: t("budgets.copies.create.success", count: result.copied, month: source) }
        flashes[:warning] = t("budgets.copies.create.skipped", names: result.skipped.to_sentence) if result.skipped.any?
        flashes
      end
  end
end
