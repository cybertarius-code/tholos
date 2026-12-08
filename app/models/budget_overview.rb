# Lo que enseña /presupuesto/:mes (US-0301): las partidas en el orden de las
# categorías, con cada padre que tiene hijas como fila de suma (ADR-0015).
class BudgetOverview
  # line: la partida (nil en la fila de un padre con hijas); children: sus hijas
  Row = Data.define(:category, :line, :children) do
    def parent?
      line.nil?
    end

    def budgeted_cents
      parent? ? children.sum(&:budgeted_cents) : line.amount_cents
    end
  end

  attr_reader :budget

  def initialize(budget)
    @budget = budget
  end

  def lines
    @lines ||= budget.lines.to_a
  end

  # Padres en su orden; dentro, las hijas con partida en el suyo
  def rows
    @rows ||= begin
      by_category = lines.index_by(&:category_id)
      roots.filter_map do |root|
        children = children_of(root).filter_map { |child| by_category[child.id] && Row.new(child, by_category[child.id], []) }
        if children.any?
          Row.new(root, nil, children)
        elsif by_category[root.id]
          Row.new(root, by_category[root.id], [])
        end
      end
    end
  end

  def budgeted_cents
    lines.sum(&:amount_cents)
  end

  # Para "Añadir partida": hojas de gasto activas sin partida este mes, por padre
  def available_categories
    taken = lines.map(&:category_id).to_set
    roots.reject(&:archived?).filter_map do |root|
      children = children_of(root).reject(&:archived?)
      options = (children.any? ? children : [ root ]).reject { |category| taken.include?(category.id) }
      [ root, options ] if options.any?
    end
  end

  private
    # Todas las de gasto del hogar (también las archivadas: pueden tener partida de antes)
    def categories
      @categories ||= Category.where(household_id: budget.household_id).expense.ordered.to_a
    end

    def roots
      categories.select(&:root?)
    end

    def children_of(root)
      (@children ||= categories.reject(&:root?).group_by(&:parent_id)).fetch(root.id, [])
    end
end
