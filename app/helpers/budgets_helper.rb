module BudgetsHelper
  # <option>s para "Añadir partida": una categoría sin hijas va sola; las hijas,
  # agrupadas bajo su padre (que no admite partida, ADR-0015)
  def budget_category_options(available)
    options = available.map do |root, categories|
      if categories == [ root ]
        tag.option("#{root.emoji} #{root.name}", value: root.id)
      else
        tag.optgroup(safe_join(categories.map { |category| tag.option(category.name, value: category.id) }),
                     label: "#{root.emoji} #{root.name}")
      end
    end
    safe_join([ tag.option(t("budgets.lines.choose"), value: ""), *options ])
  end
end
