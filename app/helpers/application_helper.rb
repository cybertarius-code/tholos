module ApplicationHelper
  THEMES = %w[system light dark].freeze

  def theme_preference
    preference = cookies[:theme]
    THEMES.include?(preference) ? preference : "system"
  end

  def dark_theme?
    theme_preference == "dark"
  end

  def system_theme?
    theme_preference == "system"
  end

  # compact: celdas estrechas de la barra inferior móvil (grid-cols-4, ~83 px a
  # 360 px): etiqueta centrada, padding mínimo y text-xs por debajo de sm (IX-0010)
  def nav_link_to(label, path, compact: false)
    # También en sus páginas interiores: /presupuesto/2026-12 marca Presupuesto
    active = current_page?(path) || request.path.start_with?("#{path}/")

    link_to label, path,
      aria: (active ? { current: "page" } : {}),
      class: class_names(
        "flex min-h-11 w-full items-center rounded-lg py-2 font-medium transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ink",
        compact ? "justify-center px-1 text-center text-xs sm:text-sm" : "px-3 text-sm",
        active ? "bg-ink text-white dark:bg-slate-100 dark:text-slate-900" : "text-slate-700 hover:bg-stone-100 dark:text-slate-200 dark:hover:bg-slate-800"
      )
  end
end
