module CategorizationRulesHelper
  # Destino: las categorías activas, por tipo, y las transferencias
  def rule_target_options(rule)
    accounts = import_accounts_by_id.values.select { |account| account.open? || account.id == rule.counter_account_id }
    transfers = accounts.map do |account|
      tag.option("#{account.name} (#{account.currency})", value: "transfer:#{account.id}", selected: account.id == rule.counter_account_id)
    end

    safe_join([
      tag.option(t("categorization_rules.form.choose_target"), value: ""),
      *import_category_groups(rule.category_id),
      (tag.optgroup(safe_join(transfers), label: t("categorization_rules.form.transfer_group")) if transfers.any?)
    ].compact)
  end

  def rule_account_options(rule)
    accounts = import_accounts_by_id.values.select { |account| account.open? || account.id == rule.account_id }
    [ [ t("categorization_rules.form.any_account"), "" ] ] + accounts.map { |account| [ account.name, account.id ] }
  end

  def rule_match_options
    CategorizationRule.matches.keys.map { |match| [ t("categorization_rules.matches.#{match}"), match ] }
  end

  def rule_direction_options
    [ [ t("categorization_rules.form.any_direction"), "" ] ] +
      CategorizationRule.directions.keys.map { |direction| [ t("categorization_rules.directions.#{direction}"), direction ] }
  end

  # "contiene «MERCADONA»"
  def rule_condition(rule)
    t("categorization_rules.conditions.#{rule.match}", pattern: rule.pattern)
  end

  # "Alimentación" o "Transferencia con Ahorro"
  def rule_target_label(rule)
    return t("categorization_rules.transfer_with", name: import_accounts_by_id[rule.counter_account_id]&.name) if rule.counter_account_id

    names = import_categories.index_by(&:id)
    category = names[rule.category_id]
    category_full_name(category, names) if category
  end

  # Condiciones opcionales y beneficiario, en una línea
  def rule_details(rule)
    amounts = [ rule.min_input, rule.max_input ]
    [
      (t("categorization_rules.details.payee", name: rule.payee) if rule.payee),
      (t("categorization_rules.details.account", name: import_accounts_by_id[rule.account_id]&.name) if rule.account_id),
      (t("categorization_rules.directions.#{rule.direction}") if rule.direction),
      (t("categorization_rules.details.between", min: amounts.first, max: amounts.last) if amounts.all?),
      (t("categorization_rules.details.from", min: amounts.first) if amounts.first && !amounts.last),
      (t("categorization_rules.details.up_to", max: amounts.last) if amounts.last && !amounts.first)
    ].compact.join(" · ")
  end

  # Por qué no se puede encender: su categoría está archivada o una cuenta, cerrada
  def rule_blocked_reason(rule)
    if import_categories.find { |category| category.id == rule.category_id }&.archived?
      t("categorization_rules.index.archived_category")
    elsif [ rule.account_id, rule.counter_account_id ].compact.any? { |id| import_accounts_by_id[id]&.closed? }
      t("categorization_rules.index.closed_account")
    end
  end
end
