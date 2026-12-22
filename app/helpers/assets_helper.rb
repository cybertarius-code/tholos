# Bienes (PRD-F5): opciones del formulario e iconos
module AssetsHelper
  ASSET_ICONS = { "property" => "⌂", "vehicle" => "⛟", "tech" => "⌨", "furniture" => "▥", "jewelry" => "◈", "other" => "◻" }.freeze

  def asset_icon(asset)
    ASSET_ICONS.fetch(asset.category)
  end

  def asset_category_options
    Asset::CATEGORIES.map { |category| [ t("assets.categories.#{category}"), category ] }
  end

  def asset_usage_options
    [ [ t("assets.form.no_usage"), "" ], *Asset::USAGES.map { |usage| [ t("assets.usages.#{usage}"), usage ] } ]
  end

  # Préstamos abiertos del hogar; al editar, también el vinculado aunque esté cerrado
  def asset_loan_options(asset)
    loans = Current.household.accounts.loan.ordered.select { |account| account.open? || account.id == asset.loan_account_id }
    [ [ t("assets.form.no_loan"), "" ], *loans.map { |account| [ "#{account.name} (#{account.currency})", account.id ] } ]
  end

  # "Vehículo · Personal"
  def asset_details(asset)
    [ t("assets.categories.#{asset.category}"), (t("assets.usages.#{asset.usage}") if asset.usage) ].compact.join(" · ")
  end
end
