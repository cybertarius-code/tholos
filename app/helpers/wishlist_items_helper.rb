module WishlistItemsHelper
  # Categorías de gasto por grupos, como en movimientos; al editar, también la
  # del deseo aunque esté archivada
  def wishlist_item_category_options(item)
    categories = Current.household.categories.where(kind: "expense").ordered.to_a
    visible = categories.select { |category| !category.archived? || category.id == item.category_id }
    children = visible.reject(&:root?).group_by(&:parent_id)

    groups = visible.select(&:root?).map do |root|
      options = [ root, *children.fetch(root.id, []) ].map do |category|
        label = category.root? ? t("transactions.form.category_general", name: category.name) : category.name
        tag.option(label, value: category.id, selected: category.id == item.category_id)
      end
      tag.optgroup(safe_join(options), label: root.name)
    end

    safe_join([ tag.option(t("wishlist_items.form.no_category"), value: ""), *groups ])
  end

  # El enlace a la tienda, solo si es http(s): ya lo exigen el modelo y el
  # CHECK de la tabla, pero se vuelve a comprobar antes de ponerlo en un href
  def wishlist_item_safe_url(item)
    uri = URI.parse(item.url.to_s)
    uri.to_s if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  def wishlist_item_priority_badge(item)
    variant = { "need" => :warning, "want" => :neutral, "nice" => :neutral }.fetch(item.priority)
    render(BadgeComponent.new(variant: variant)) { t("wishlist_items.priorities.#{item.priority}") }
  end

  # Enlace de un filtro de la galería, que conserva el otro filtro
  def wishlist_filter_link(label, current:, **filter)
    query = { estado: @status, prioridad: @priority }.merge(filter)
    query[:estado] = nil if query[:estado] == "wished"
    link_to label, wishlist_items_path(query.compact), aria: (current ? { current: "page" } : {}),
      class: class_names("inline-flex min-h-9 items-center rounded-full border px-3 text-sm font-medium",
                         current ? "border-ink bg-ink text-white dark:border-slate-100 dark:bg-slate-100 dark:text-slate-900" : "border-line text-ink hover:bg-stone-50 dark:text-slate-100 dark:hover:bg-slate-800")
  end
end
