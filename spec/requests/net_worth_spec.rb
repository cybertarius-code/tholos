require "rails_helper"

# Resumen del patrimonio (US-0507), en /patrimonio
RSpec.describe "Net worth", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  before { sign_in_as(user) }

  def page
    Nokogiri::HTML(response.body)
  end

  def text(selector)
    page.at_css(selector)&.text&.squish
  end

  it "sin nada dado de alta, un estado vacío" do
    get net_worth_path

    expect(response.body).to include(I18n.t("net_worth.show.empty_title"), new_account_path)
  end

  it "enseña la cifra, cada clase con su importe y las partidas con su enlace" do
    checking = create(:account, household: household, name: "Corriente", opening_balance_cents: 500_000)
    loan = create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000)
    car = create(:asset, household: household, name: "Coche", loan_account_id: loan.id)

    get net_worth_path

    expect(text("[data-figure='net_worth']")).to eq("9.000,00 €")
    expect(page.css("[data-class] dd").map { |node| node.text.squish }).to eq([ "5.000,00 €", "0,00 €", "12.000,00 €", "−8.000,00 €" ])
    expect(text("[data-breakdown='assets'] li")).to eq("Coche 12.000,00 €")
    expect(text("[data-breakdown='liabilities'] li")).to eq("Préstamo coche −8.000,00 €")
    [ account_path(checking), account_path(loan), net_worth_asset_path(car) ].each do |path|
      expect(page.at_css("[data-breakdown] a[href='#{path}']")).to be_present
    end
    expect(page.at_css("[data-breakdown='investments']")).to be_nil
    expect(page.at_css("[data-excluded]")).to be_nil
  end

  it "avisa de lo que queda fuera y de lo que no tiene precio" do
    create(:account, household: household, name: "Dólares", currency: "USD", opening_balance_cents: 20_000)
    create(:account, household: household, name: "Comunes", opening_balance_cents: 5_000, include_in_net_worth: false)
    create(:trade, holding: create(:holding, household: household))

    get net_worth_path

    excluded = page.css("[data-excluded] li").map { |node| node.text.squish }
    expect(excluded).to contain_exactly("Dólares En USD, sin conversión hasta F6 200,00 $", "Comunes Marcado para no contar 50,00 €")
    expect(text("#net-worth-unvalued")).to eq(I18n.t("net_worth.show.unvalued", count: 1))
    expect(text("[data-breakdown='investments']")).to include("Sin precio")
  end
end
