# Patrimonio neto (PRD-F5 §6)
module NetWorthHelper
  def net_worth_money(cents, currency)
    MoneyComponent.new(cents: cents, currency: currency).formatted_amount
  end

  # Ficha de la cuenta, la posición o el bien de una partida
  def net_worth_item_path(item)
    case item
    when Account then account_path(item)
    when Holding then holding_path(item)
    when Asset then net_worth_asset_path(item)
    end
  end
end
