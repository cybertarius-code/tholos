module GoalsHelper
  # Movimientos que ofrece el selector de una aportación enlazada
  CONTRIBUTION_TRANSACTIONS = 50

  def goal_kind_options
    Goal::KINDS.map { |kind| [ t("goals.kinds.#{kind}"), kind ] }
  end

  # Cuentas que puede seguir: de activo para acumular, tarjetas y préstamos para
  # amortizar (el formulario enseña el grupo de la dirección con data-direction).
  # Al editar, también la vinculada aunque esté cerrada.
  def goal_account_options(goal)
    accounts = Current.household.accounts.ordered.to_a.select { |account| account.open? || account.id == goal.account_id }
    groups = accounts.partition { |account| !account.liability? }.zip(%w[ build_up pay_down ]).map do |list, direction|
      next if list.empty?

      options = list.map { |account| tag.option("#{account.name} (#{account.currency})", value: account.id, selected: account.id == goal.account_id) }
      tag.optgroup(safe_join(options), label: t("goals.form.account_groups.#{direction}"), data: { direction: direction })
    end
    safe_join([ tag.option(t("goals.form.choose_account"), value: ""), *groups.compact ])
  end

  # Aviso al dejar de seguir la cuenta guardada
  def goal_source_change_warning(goal)
    account = Account.find_by(id: goal.account_id_in_database, household_id: goal.household_id) if goal.account_id_in_database
    account ? t("goals.form.source_change.to_contributions", account: account.name) : ""
  end

  def goal_priority_options
    [ [ t("goals.form.no_priority"), "" ] ] + Goal::PRIORITIES.map { |priority| [ t("goals.priorities.#{priority}"), priority ] }
  end

  def goal_status_options
    Goal::STATUSES.map { |status| [ t("goals.statuses.#{status}"), status ] }
  end

  def goal_money(cents, goal)
    MoneyComponent.new(cents: cents, currency: goal.currency).formatted_amount
  end

  # "40 %" sin decimales; por encima de 100 se enseña tal cual
  def goal_percent(goal)
    number_to_percentage((goal.progress * 100).floor, precision: 0)
  end

  # Ancho de la barra, de 0 a 100
  def goal_bar_width(goal)
    (goal.progress * 100).to_f.clamp(0, 100).round(1)
  end

  def goal_bar_class(goal)
    { "completed" => "bg-success", "behind" => "bg-warning" }.fetch(goal.state, "bg-accent")
  end

  # Chip del estado calculado (US-0403)
  def goal_state_badge(goal)
    state = goal.state
    variant = { "on_track" => :neutral, "behind" => :warning, "completed" => :success, "paused" => :neutral,
                "archived" => :neutral }.fetch(state)
    render(BadgeComponent.new(variant: variant)) { t("goals.states.#{state}") }
  end

  # Importe redondeado a unidades, para el ritmo: "~4.567 €"
  def goal_rounded_money(cents, goal)
    I18n.with_locale(:es) { Money.new(cents, goal.currency).format(locale: :es, no_cents: true) }
  end

  # "Ahorra ~150 €/mes" o "Amortiza ~150 €/mes"; nil sin ritmo
  def goal_pace(goal)
    cents = goal.required_monthly_cents
    t("goals.pace.#{goal.direction}", amount: goal_rounded_money(cents, goal)) if cents
  end

  # "Faltan 40 días", "Vence hoy" o "Venció hace 3 días"; nil sin fecha
  def goal_days_left(goal)
    days = goal.days_left
    return if days.nil? || goal.state == "completed"

    if days.positive? then t("goals.days_left.future", count: days)
    elsif days.zero? then t("goals.days_left.today")
    else t("goals.days_left.past", count: -days)
    end
  end

  # Movimientos recientes que se pueden enlazar (US-0406); al fallar el alta,
  # también el elegido
  def contribution_transaction_options(goal, contribution)
    movements = Contribution.linkable_transactions(goal).recent_first.limit(CONTRIBUTION_TRANSACTIONS)
      .includes(:account, :category).to_a
    options = movements.map do |movement|
      tag.option(contribution_transaction_label(movement), value: movement.id, selected: movement.id == contribution.transaction_id)
    end
    safe_join([ tag.option(t("goals.tabs.contributions.no_transaction"), value: ""), *options ])
  end

  # "12 dic 2026 · Mercadona · Corriente · −45,30 €"
  def contribution_transaction_label(movement)
    name = movement.payee.presence || movement.category&.name ||
      (movement.transfer? ? t("goals.tabs.contributions.transfer") : t("goals.tabs.contributions.no_category"))
    [ l(movement.date, format: :short), name, movement.account.name,
      MoneyComponent.new(cents: movement.amount_cents, currency: movement.currency).formatted_amount ].join(" · ")
  end
end
