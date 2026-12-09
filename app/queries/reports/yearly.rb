# Informe anual (US-0306): las cifras y el desglose de Reports::Period para un
# año natural, con los ingresos y gastos de cada mes. Los meses sin datos salen
# a cero: el gráfico enseña siempre los 12.
module Reports
  class Yearly < Period
    # Un mes del año; balance acumulado desde enero
    Month = Data.define(:month, :income_cents, :expense_cents, :cumulative_balance_cents) do
      def balance_cents = income_cents - expense_cents
    end

    attr_reader :year

    def initialize(household, year, categories: nil)
      @year = Integer(year)
      super(household, Date.new(@year).all_year, categories: categories)
    end

    def months
      @months ||= begin
        by_month = base_entries.group_by(&:month)
        cumulative = 0
        (1..12).map do |number|
          month = Date.new(year, number)
          list = by_month.fetch(month, [])
          income = list.select { |entry| entry.flow == "income" }.sum(&:cents)
          expense = list.select { |entry| entry.flow == "expense" }.sum(&:cents)
          cumulative += income - expense
          Month.new(month, income, expense, cumulative)
        end
      end
    end
  end
end
