require "rails_helper"

RSpec.describe "Candidatos a recurrentes", type: :request do
  let(:membership) { create(:membership) }
  let(:household) { membership.household }
  let(:account) { create(:account, household: household) }
  let(:category) { create(:category, household: household, name: "Series") }

  before do
    travel_to Date.new(2027, 3, 10)
    [ Date.new(2027, 1, 5), Date.new(2027, 2, 5), Date.new(2027, 3, 5) ].each do |date|
      create(:transaction, account: account, category: category, payee: "NETFLIX", amount_cents: -1_399, date: date)
    end
    sign_in_as(membership.user)
  end

  def page
    Nokogiri::HTML(response.body)
  end

  it "salen en Recurrentes y «Crear» abre el alta rellena, que al guardarse los cubre" do
    get recurring_payments_path
    link = page.at_css('a[aria-label="Crear el pago recurrente NETFLIX"]')
    expect(response.body).to include("13,99 € · 3 cargos seguidos")

    get link[:href]
    values = %w[ name amount_input starts_on ].to_h { |field| [ field, page.at_css("[name='recurring_payment[#{field}]']")[:value] ] }
    expect(values).to eq("name" => "NETFLIX", "amount_input" => "13,99", "starts_on" => "2027-04-05")
    expect(page.css("select option[selected]").map(&:text)).to include("Series (general)").or include("Series")

    post recurring_payments_path, params: { recurring_payment: { flow: "expense", frequency: "monthly", account_id: account.id, **values } }
    get recurring_payments_path
    expect(page.at_css("#recurring_candidates")).to be_nil
  end

  it "«Descartar» lo quita para siempre, también si se pulsa dos veces, y solo en este hogar" do
    get recurring_payments_path
    form = page.at_css("form[action='#{recurring_payments_dismissals_path}']")
    fields = form.css("input[name^=dismissal]").to_h { |input| [ input[:name][/\[(.+)\]/, 1], input[:value] ] }

    2.times { post recurring_payments_dismissals_path, params: { dismissal: fields } }
    expect(response).to redirect_to(recurring_payments_path)
    expect(RecurringCandidateDismissal.pluck(:household_id)).to eq([ household.id ])

    get recurring_payments_path
    expect(page.at_css("#recurring_candidates")).to be_nil
  end

  it "no salen en las pestañas de pausados y cancelados" do
    get recurring_payments_path(estado: "paused")
    expect(page.at_css("#recurring_candidates")).to be_nil
  end

  it "rechaza un descarte sin beneficiario" do
    post recurring_payments_dismissals_path, params: { dismissal: { payee_key: "", amount_cents: "0" } }
    expect(response).to have_http_status(:unprocessable_content)
  end
end
