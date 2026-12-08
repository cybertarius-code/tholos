require "rails_helper"

# Copiar el presupuesto del mes anterior (US-0302)
RSpec.describe Budget, "copy_from_previous!" do
  let(:household) { create(:household) }
  let(:groceries) { create(:category, household: household, name: "Supermercado") }
  let(:leisure) { create(:category, household: household, name: "Ocio") }
  let(:gifts) { create(:category, household: household, name: "Regalos") }

  def lines(budget)
    BudgetLine.where(budget_id: budget.id).order(:category_id).pluck(:category_id, :amount_cents)
  end

  it "copia las partidas del mes anterior con los mismos importes, sin tocar el anterior" do
    october = household.budgets.create!(month: Date.new(2026, 10, 1), income_goal_cents: 300_000)
    october.lines.create!(category_id: groceries.id, amount_input: "300")
    october.lines.create!(category_id: leisure.id, amount_input: "80")
    november = household.budgets.create!(month: Date.new(2026, 11, 1))

    result = november.copy_from_previous!

    expect(result).to have_attributes(source: october, copied: 2, skipped: [])
    expect(lines(november)).to eq(lines(october))
    expect(november.reload.income_goal_cents).to eq(300_000)
    expect(lines(october)).to eq([ [ groceries.id, 30_000 ], [ leisure.id, 8_000 ] ])
  end

  it "si falta el mes anterior, copia del más reciente; sin ninguno, se queda vacío" do
    august = household.budgets.create!(month: Date.new(2026, 8, 1))
    august.lines.create!(category_id: groceries.id, amount_input: "250")
    november = household.budgets.create!(month: Date.new(2026, 11, 1))

    expect(november.copy_from_previous!.source).to eq(august)
    expect(lines(november)).to eq([ [ groceries.id, 25_000 ] ])

    first = household.budgets.create!(month: Date.new(2026, 7, 1))
    expect(first.copy_from_previous!).to have_attributes(source: nil, copied: 0)
    expect(lines(first)).to be_empty
  end

  it "no duplica ni pisa las partidas que el mes ya tiene, ni su objetivo de ingresos" do
    october = household.budgets.create!(month: Date.new(2026, 10, 1), income_goal_cents: 300_000)
    october.lines.create!(category_id: groceries.id, amount_input: "300")
    november = household.budgets.create!(month: Date.new(2026, 11, 1), income_goal_cents: 250_000)
    november.lines.create!(category_id: groceries.id, amount_input: "350")

    expect(november.copy_from_previous!.copied).to eq(0)
    expect(lines(november)).to eq([ [ groceries.id, 35_000 ] ])
    expect(november.reload.income_goal_cents).to eq(250_000)
  end

  it "omite y nombra las partidas cuya categoría está archivada o ahora tiene hijas" do
    october = household.budgets.create!(month: Date.new(2026, 10, 1))
    october.lines.create!(category_id: groceries.id, amount_input: "300")
    october.lines.create!(category_id: leisure.id, amount_input: "80")
    october.lines.create!(category_id: gifts.id, amount_input: "50")
    gifts.update!(archived_at: Time.current)
    # Una hija nueva bajo Ocio: su partida de octubre pasa a la hija (US-0301)
    cinema = household.categories.create!(name: "Cine", parent_id: leisure.id, color: "navy", icon: "tag")
    cinema.update!(archived_at: Time.current)
    november = household.budgets.create!(month: Date.new(2026, 11, 1))

    result = november.copy_from_previous!
    expect(result.copied).to eq(1)
    expect(result.skipped).to eq(%w[ Cine Regalos ])
    expect(lines(november)).to eq([ [ groceries.id, 30_000 ] ])
  end
end
