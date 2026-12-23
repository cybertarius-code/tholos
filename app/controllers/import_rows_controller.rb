# Corregir una fila de un extracto cargado y decidir qué es (US-0113). Se
# envía desde su Turbo Frame y responde con la fila.
class ImportRowsController < ApplicationController
  def update
    @row = ImportRow.joins(:import).where(imports: { household_id: Current.household.id }).includes(:import, :categorization_rule).find(params[:id])
    return head :unprocessable_content if @row.locked?

    @row.commit_error = nil
    suggestion = Imports::RuleSuggestion.new(@row)
    saved = @row.update(row_params)
    render partial: "imports/row", status: (saved ? :ok : :unprocessable_content),
      locals: { row: @row, summary: ImportRow.summary(@row.import_id), suggested_rule: (suggestion.rule if saved) }
  end

  private
    def row_params
      params.expect(import_row: %i[ date amount_input concept decision counter_amount_input ])
    end
end
