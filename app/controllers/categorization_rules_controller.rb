# Reglas de categorización de los extractos (US-0604), en Ajustes
class CategorizationRulesController < ApplicationController
  layout :modal_layout, only: %i[ new create ]

  # Desde un extracto (US-0605): la regla llega rellena y, al crearla, se aplica
  # a sus filas sin decidir
  before_action :set_import, only: %i[ new create ]
  before_action :set_rule, only: %i[ edit update destroy ]

  def index
    @rules = Current.household.categorization_rules.ordered.to_a
  end

  def new
    @rule = Current.household.categorization_rules.new(params.fetch(:categorization_rule, {}).permit(:pattern, :target, :payee))
  end

  def create
    @rule = Current.household.categorization_rules.new(rule_params)

    if @rule.save
      return apply_to_import if @import

      redirect_to categorization_rules_path, success: t(".success")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @rule.update(rule_params)
      redirect_to categorization_rules_path, success: t(".success"), status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @rule.destroy!
    redirect_to categorization_rules_path, success: t(".success"), status: :see_other
  end

  private
    def set_import
      @import = Current.household.imports.staged.find(params[:import_id]) if params[:import_id].present?
    end

    # Solo se cambian en la página las filas propuestas: lo que haya a medio
    # escribir en las demás no se pierde
    def apply_to_import
      ids = Imports::Propose.call(@import)
      rows = ImportRow.where(import_id: @import.id, id: ids).includes(:import, :category, :categorization_rule).order(:line).to_a
      message = t("categorization_rules.create.applied", count: rows.count { |row| row.categorization_rule_id == @rule.id })
      return redirect_to account_import_path(@import.account_id, @import), success: message unless modal_request?

      render turbo_stream: [
        turbo_stream.update("modal"),
        turbo_stream.append("flash", partial: "shared/flash_message", locals: { variant: :success, message: message, permanent: true }),
        turbo_stream.replace("import_summary", partial: "imports/summary", locals: { summary: ImportRow.summary(@import.id) }),
        *rows.map { |row| turbo_stream.replace(row, partial: "imports/row", locals: { row: row }) }
      ]
    end

    def set_rule
      @rule = Current.household.categorization_rules.find(params[:id])
    end

    def rule_params
      params.expect(categorization_rule: %i[ pattern match target payee account_id direction min_input max_input enabled ])
    end
end
