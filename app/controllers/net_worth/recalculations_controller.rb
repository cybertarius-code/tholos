module NetWorth
  # Recalcular un snapshot automático ya guardado (US-0508, PRD-F5 §10)
  class RecalculationsController < ApplicationController
    def create
      snapshot = NetWorthSnapshot.auto.find_by!(household_id: Current.household.id, id: params[:net_worth_snapshot_id])
      snapshot.recalculate!
      redirect_to net_worth_snapshot_path(snapshot), success: t(".success"), status: :see_other
    end
  end
end
