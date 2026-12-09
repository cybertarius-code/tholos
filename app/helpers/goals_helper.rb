module GoalsHelper
  def goal_kind_options
    Goal::KINDS.map { |kind| [ t("goals.kinds.#{kind}"), kind ] }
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

  def goal_status_variant(goal)
    { "active" => :neutral, "paused" => :warning, "completed" => :success, "archived" => :neutral }.fetch(goal.status)
  end
end
