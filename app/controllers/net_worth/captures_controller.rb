module NetWorth
  # "Registrar patrimonio" (US-0508): guarda el de hoy; si ya hay uno, lo sustituye
  class CapturesController < ApplicationController
    def create
      snapshot = NetWorthSnapshot.capture!(Current.household, source: "manual")
      redirect_to net_worth_snapshot_path(snapshot), success: t(".success"), status: :see_other
    end
  end
end
