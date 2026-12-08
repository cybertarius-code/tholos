module Budgets
  # Partidas del presupuesto (US-0301). El importe se edita en línea: el
  # formulario se carga en el Turbo Frame de la partida y, al guardar, se
  # recarga la página para que los totales cuadren.
  class LinesController < ApplicationController
    before_action :set_budget
    before_action :set_line, only: %i[ edit update destroy ]

    def create
      line = @budget.lines.new(line_params)
      if line.save
        redirect_to budget_path(@budget), success: t(".success", name: line_name(line))
      else
        redirect_to budget_path(@budget), error: line.errors.full_messages.to_sentence
      end
    end

    def edit
    end

    def update
      if @line.update(line_params.slice(:amount_input))
        redirect_to budget_path(@budget), success: t(".success", name: line_name(@line))
      else
        redirect_to budget_path(@budget), error: @line.errors.full_messages.to_sentence
      end
    end

    def destroy
      @line.destroy!
      redirect_to budget_path(@budget), success: t(".success", name: line_name(@line))
    end

    private
      def set_budget
        month = Budget.parse_month(params[:budget_month]) || raise(ActiveRecord::RecordNotFound)
        @budget = Current.household.budgets.find_by!(month: month)
      end

      def set_line
        @line = @budget.lines.includes(:category, :account).find(params[:id])
      end

      def line_params
        params.expect(budget_line: %i[ category_id account_id amount_input ])
      end

      def line_name(line)
        line.category_id ? Category.where(id: line.category_id).pick(:name) : Account.where(id: line.account_id).pick(:name)
      end
  end
end
