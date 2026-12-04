require "rails_helper"

RSpec.describe CalendarComponent, type: :component do
  let(:household) { create(:household) }
  let(:checking) { create(:account, household: household, name: "Corriente") }
  let(:today) { Date.new(2026, 12, 4) }

  before { travel_to today }

  def render_month(month)
    upcoming = RecurringPayments::Upcoming.new(household, from: month.beginning_of_month, to: month.end_of_month)
    render_inline(described_class.new(month: month, items_by_date: upcoming.by_date))
  end

  it "pinta el mes en semanas de lunes a domingo con los vencimientos de cada día" do
    household.recurring_payments.create!(name: "Netflix", flow: "expense", account_id: checking.id, amount_input: "13,99",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 7))

    render_month(Date.new(2026, 12, 1))
    expect(page).to have_content("Diciembre 2026")
    expect(page.all("thead th").map(&:text)).to eq(%w[ lun mar mié jue vie sáb dom ])
    # Diciembre de 2026 empieza en martes: la rejilla arranca el lunes 30/11
    expect(page.first("td")["data-date"]).to eq("2026-11-30")
    expect(page).to have_css("td[data-date='2026-12-07'] li", text: "Netflix")
    expect(page).to have_css("h3", text: "Lunes, 7 de diciembre de 2026")
  end

  it "enlaza al mes anterior y al siguiente" do
    render_month(Date.new(2027, 1, 1))
    expect(page).to have_link(href: "/recurrentes/calendario?mes=2026-12")
    expect(page).to have_link(href: "/recurrentes/calendario?mes=2027-02")
  end

  it "un mes sin vencimientos lo dice en la lista móvil" do
    render_month(Date.new(2027, 1, 1))
    expect(page).to have_content(I18n.t("recurring_payments.calendars.show.empty"))
  end
end
