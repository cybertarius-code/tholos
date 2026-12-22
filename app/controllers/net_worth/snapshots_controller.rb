module NetWorth
  # Histórico del patrimonio (US-0508), en /patrimonio/historico: lista, detalle
  # con desglose y alta de un mes pasado con solo los totales
  class SnapshotsController < ApplicationController
    def index
      @snapshots = Current.household.net_worth_snapshots.recent_first.to_a
    end

    def show
      @snapshot = Current.household.net_worth_snapshots.find(params[:id])
      @lines = @snapshot.lines.order(:id).group_by(&:classification)
    end

    def new
      @snapshot = Current.household.net_worth_snapshots.new(date: Date.current.beginning_of_month - 1)
    end

    def create
      @snapshot = NetWorthSnapshot.for_totals(Current.household, snapshot_params)

      if @snapshot.save
        redirect_to net_worth_snapshots_path, success: t(".success")
      else
        render :new, status: :unprocessable_content
      end
    end

    # Solo los manuales: uno automático no se puede volver a generar
    def destroy
      Current.household.net_worth_snapshots.manual.find(params[:id]).destroy!
      redirect_to net_worth_snapshots_path, success: t(".success"), status: :see_other
    end

    private
      def snapshot_params
        params.expect(net_worth_snapshot: %i[ date assets_input liabilities_input ])
      end
  end
end
