module BudgetsHelper
  # <option>s para "Añadir partida": una categoría sin hijas va sola; las hijas,
  # agrupadas bajo su padre (que no admite partida, ADR-0015)
  # selected: la categoría que viene de "Presupuestar" en no presupuestados (US-0308)
  def budget_category_options(available, selected: nil)
    options = available.map do |root, categories|
      if categories == [ root ]
        tag.option("#{root.emoji} #{root.name}", value: root.id, selected: root.id == selected)
      else
        tag.optgroup(safe_join(categories.map { |category| tag.option(category.name, value: category.id, selected: category.id == selected) }),
                     label: "#{root.emoji} #{root.name}")
      end
    end
    safe_join(options)
  end
end
