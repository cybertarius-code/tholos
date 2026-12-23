module ImportsHelper
  # Decisión de una fila: "Sin decidir", "Omitir", las categorías activas en
  # dos grupos, gastos e ingresos (la categoría da el tipo, como en US-0104), y
  # (US-0114) "Transferencia a/desde" otra cuenta y "Ya registrado"
  def import_decision_options(row)
    safe_join([
      tag.option(t("imports.row.undecided"), value: "", selected: row.undecided?),
      tag.option(t("imports.row.skip"), value: "skip", selected: row.skipped?),
      *import_category_groups(row.category_id),
      import_transfer_group(row),
      import_recorded_group(row)
    ].compact)
  end

  # Por qué Tholos propone la decisión de esta fila (US-0603)
  def import_proposal_reason(row)
    if row.proposal_recorded?
      movement = import_candidates(row.import).find { |candidate| candidate.id == row.matched_transaction_id } if row.import.staged?
      movement ? t("imports.row.reasons.recorded_on", date: l(movement.date, format: :short)) : t("imports.row.already_recorded")
    elsif row.proposal_transfer?
      t("imports.row.reasons.transfer", name: import_accounts_by_id[row.counter_account_id]&.name)
    elsif row.proposal_rule?
      row.categorization_rule ? t("imports.row.reasons.rule", pattern: row.categorization_rule.pattern) : t("imports.row.reasons.deleted_rule")
    end
  end

  # <optgroup> de gastos e ingresos con las categorías activas y la elegida
  def import_category_groups(selected_id)
    names = import_categories.index_by(&:id)
    Category::KINDS.map do |kind|
      options = import_categories.select { |category| category.kind == kind && (!category.archived? || category.id == selected_id) }.map do |category|
        tag.option(category_full_name(category, names), value: category.id, selected: category.id == selected_id)
      end
      tag.optgroup(safe_join(options), label: t("imports.row.kinds.#{kind}"))
    end
  end

  # Moneda de la cuenta importada: el extracto no la trae
  def import_currency(row)
    import_accounts_by_id.fetch(row.import.account_id).currency
  end

  # Como ImportRow#cross_currency_transfer?, sin una consulta por fila
  def import_cross_currency?(row)
    row.transfer? && ![ nil, import_currency(row) ].include?(import_accounts_by_id[row.counter_account_id]&.currency)
  end

  # Texto de la decisión de una fila bloqueada o confirmada
  def import_decision_label(row)
    if row.skipped? then t("imports.row.skip")
    elsif row.transfer?
      name = import_accounts_by_id[row.counter_account_id]&.name
      label = row.amount_cents.negative? ? t("imports.row.transfer_to", name: name) : t("imports.row.transfer_from", name: name)
      return label unless row.counter_amount_cents

      "#{label} (#{MoneyComponent.new(cents: row.counter_amount_cents, currency: import_accounts_by_id[row.counter_account_id].currency).formatted_amount})"
    elsif row.already_recorded? then t("imports.row.already_recorded")
    else row.category&.name
    end
  end

  # Compartidos con las reglas (CategorizationRulesHelper): una consulta por petición
  def import_accounts_by_id
    @import_accounts_by_id ||= Current.household.accounts.ordered.to_a.index_by(&:id)
  end

  def import_categories
    @import_categories ||= Current.household.categories.ordered.to_a
  end

  private
    # Cuentas activas del hogar distintas de la importada. El signo de la fila da
    # la dirección. Las de otra moneda la dicen, y llevan data-currency para que
    # el formulario pida el importe en ella (US-0611).
    def import_transfer_group(row)
      imported = import_accounts_by_id.fetch(row.import.account_id)
      accounts = import_accounts_by_id.values.select do |account|
        account.id != imported.id && (account.open? || account.id == row.counter_account_id)
      end
      return if accounts.empty?

      options = accounts.map do |account|
        other_currency = account.currency unless account.currency == imported.currency
        tag.option(other_currency ? "#{account.name} (#{other_currency})" : account.name, value: "transfer:#{account.id}",
                   selected: account.id == row.counter_account_id, data: { currency: other_currency })
      end
      label = row.amount_cents.to_i.negative? ? t("imports.row.transfer_to_group") : t("imports.row.transfer_from_group")
      tag.optgroup(safe_join(options), label: label)
    end

    # Movimientos de la cuenta con el mismo importe, sin huella y a ± 7 días
    def import_recorded_group(row)
      candidates = import_candidates(row.import).select do |movement|
        movement.amount_cents == row.amount_cents && row.date && (movement.date - row.date).abs <= ImportRow::MATCH_WINDOW
      end
      return if candidates.empty?

      options = candidates.map do |movement|
        description = movement.payee.presence || movement.notes.presence ||
          (movement.transfer_id ? t("imports.row.transfer_movement") : t("imports.row.movement"))
        label = "#{l(movement.date, format: :short)} · #{description} · #{MoneyComponent.new(cents: movement.amount_cents, currency: movement.currency).formatted_amount}"
        tag.option(label, value: "recorded:#{movement.id}", selected: movement.id == row.matched_transaction_id)
      end
      tag.optgroup(safe_join(options), label: t("imports.row.already_recorded_group"))
    end

    # Una consulta por importación: todos los candidatos de todas sus filas
    def import_candidates(import)
      @import_candidates ||= {}
      @import_candidates[import.id] ||= begin
        rows = ImportRow.where(import_id: import.id).where.not(proposal: ImportRow::LOCKED_PROPOSALS)
        range = rows.pick(Arel.sql("MIN(date) - #{ImportRow::MATCH_WINDOW}"), Arel.sql("MAX(date) + #{ImportRow::MATCH_WINDOW}"))
        if range.compact.size == 2
          Transaction.where(account_id: import.account_id, household_id: import.household_id, import_ref: nil, date: range[0]..range[1])
            .where(amount_cents: rows.select(:amount_cents)).order(:date, :id).to_a
        else
          []
        end
      end
    end
end
