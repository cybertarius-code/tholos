require "csv"

# CSV de un informe mensual o anual (US-0309): resumen, meses (en el anual) y
# filas por categoría. Pensado para abrirse en Excel o Numbers en español:
# separador ";", coma decimal sin separador de miles y UTF-8 con BOM. Importes
# en la moneda del informe; los gastos en positivo, como en pantalla.
module Reports
  class CsvExport
    BOM = "﻿".freeze
    FIGURES = %i[ income_cents expense_cents balance_cents savings_cents debt_payment_cents adjustments_cents ].freeze

    def initialize(report, title:)
      @report = report
      @title = title
    end

    def to_csv
      BOM + CSV.generate(col_sep: ";") do |csv|
        csv << [ label("title"), @title ]
        csv << [ label("currency"), @report.currency ]
        csv << []
        summary(csv)
        months(csv) if @report.respond_to?(:months)
        categories(csv)
      end
    end

    private
      def summary(csv)
        csv << [ label("figure"), label("amount") ]
        FIGURES.each { |figure| csv << [ label("figures.#{figure}"), money(@report.public_send(figure)) ] }
        rate = @report.savings_rate
        csv << [ label("savings_rate"), rate && decimal(rate.round(1)) ]
        { "converted_currency" => @report.converted_currencies, "other_currency" => @report.other_currencies }.each do |key, currencies|
          currencies.each do |code, totals|
            csv << [ label(key, currency: code), label("other_currency_totals", income: money(totals[:income]), expense: money(totals[:expense])) ]
          end
        end
        csv << []
      end

      def months(csv)
        csv << [ label("month"), label("figures.income_cents"), label("figures.expense_cents"), label("figures.balance_cents"), label("cumulative") ]
        @report.months.each do |month|
          csv << [ month.month.strftime("%Y-%m"), money(month.income_cents), money(month.expense_cents),
                   money(month.balance_cents), money(month.cumulative_balance_cents) ]
        end
        csv << []
      end

      # Una fila por hoja: las hijas (y la "(general)") con su padre al lado,
      # para que sumar la columna de importes dé el total sin contar dos veces
      def categories(csv)
        csv << [ label("flow"), label("group"), label("category"), label("subcategory"), label("amount"), label("share") ]
        @report.expense_groups.each do |group|
          group.rows.each { |row| leaf_rows(csv, row, "expense", I18n.t("categories.report_groups.#{group.report_group}"), @report.expense_cents) }
        end
        uncategorized = @report.uncategorized_expense
        leaf_rows(csv, uncategorized, "expense", nil, @report.expense_cents) if uncategorized
        @report.income_rows.each { |row| leaf_rows(csv, row, "income", nil, @report.income_cents) }
      end

      def leaf_rows(csv, row, flow, group, total)
        parent = row.uncategorized? ? I18n.t("reports.uncategorized") : row.category.name
        leaves = row.children.any? ? row.children : [ nil ]
        leaves.each do |child|
          cents = (child || row).cents
          name = child && (child.general ? I18n.t("reports.general", name: child.category.name) : child.category.name)
          share = total.positive? ? decimal(Rational(cents * 100, total).round(1)) : nil
          csv << [ label("flows.#{flow}"), group, parent, name, money(cents), share ]
        end
      end

      # 1234,56 y -14,60: sin pasar por coma flotante
      def money(cents)
        "#{"-" if cents.negative?}#{cents.abs / 100},#{format("%02d", cents.abs % 100)}"
      end

      # Un decimal: 87,5
      def decimal(value)
        format("%.1f", value).tr(".", ",")
      end

      def label(key, **options)
        I18n.t("reports.csv.#{key}", **options)
      end
  end
end
