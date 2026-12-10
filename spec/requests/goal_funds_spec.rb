require "rails_helper"

# Galería de huchas (US-0407): pestaña Huchas en /metas
RSpec.describe "Goal funds gallery", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  def fund(name, target_cents, contributed_cents = nil, **attributes)
    create(:goal, :sinking_fund, household: household, name: name, target_cents: target_cents, **attributes).tap do |goal|
      Contribution.create!(goal: goal, amount_cents: contributed_cents, date: Date.current) if contributed_cents
    end
  end

  it "sin huchas, un estado vacío que ofrece crear una" do
    get goals_path(tipo: "huchas")

    expect(response.body).to include(I18n.t("goals.funds.empty_title"))
    expect(response.body).to include(%(href="#{new_goal_path(kind: 'sinking_fund')}"))
  end

  it "solo huchas, con lo asignado y las completas aparte" do
    fund("Seguro del coche", 60_000, 5_000)
    fund("Regalo mamá", 10_000, 10_000)
    fund("Vieja", 10_000, 1_000, status: "archived")
    create(:goal, household: household, name: "Fondo de emergencia")

    get goals_path(tipo: "huchas")
    body = Nokogiri::HTML(response.body)

    expect(body.css("[data-group='active'] li a").map(&:text)).to eq([ "Seguro del coche" ])
    expect(body.css("[data-group='completed'] li a").map(&:text)).to eq([ "Regalo mamá" ])
    expect(body.at_css("[data-figure='assigned']").text.squish).to eq("Asignado a huchas: 150,00 €")
    expect(response.body).to include("50,00 € de 600,00 €").and include("Activa (1)").and include("Completa (1)")
    expect(response.body).not_to include("Fondo de emergencia", "Vieja")
  end

  it "la pestaña Metas deja fuera las huchas" do
    fund("Seguro del coche", 60_000)
    create(:goal, household: household, name: "Fondo de emergencia")

    get goals_path
    expect(response.body).to include("Fondo de emergencia")
    expect(response.body).not_to include("Seguro del coche")
  end

  it "al crear una hucha vuelve a la pestaña Huchas" do
    post goals_path, params: { goal: { name: "Navidad", kind: "sinking_fund", target_input: "300" } }

    expect(response).to redirect_to(goals_path(tipo: "huchas"))
  end

  it "no hace N+1 con más huchas" do
    fund("Una", 10_000, 1_000)
    get goals_path(tipo: "huchas")
    few = count_queries { get goals_path(tipo: "huchas") }

    5.times { |i| fund("Hucha #{i}", 10_000, 2_000) }
    expect(count_queries { get goals_path(tipo: "huchas") }).to eq(few)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
