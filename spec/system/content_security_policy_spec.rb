require "rails_helper"

# La CSP no bloquea nada propio (TSK-0005): recorre las páginas con gráficos, barras
# de progreso y scripts, y mira los avisos de la consola del navegador.
RSpec.describe "Content-Security-Policy", type: :system do
  let(:user) { create(:user, :with_household) }
  let(:household) { Membership.find_by!(user: user).then { |membership| Household.find(membership.household_id) } }

  def violations
    page.driver.browser.logs.get(:browser).map(&:message).grep(/Content Security Policy/i)
  end

  before do
    account = create(:account, household: household)
    category = create(:category, household: household)
    create(:transaction, household: household, account: account, category: category, amount_cents: -2_500, date: Date.current)
    create(:goal, household: household)
  end

  it "no salta en las páginas de la aplicación" do
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password1234"
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)

    [ dashboard_path, monthly_report_path(Date.current.strftime("%Y-%m")), yearly_report_path(Date.current.year), net_worth_path,
      goals_path, budget_path(Date.current.strftime("%Y-%m")), transactions_path, settings_path ].each do |path|
      visit path
      expect(page).to have_css("h1")
      expect(violations).to eq([]), "#{path}: #{violations}"
    end
  end

  it "un script sin nonce no se ejecuta" do
    visit new_session_path
    page.execute_script(<<~JS)
      const script = document.createElement("script")
      script.textContent = "document.body.dataset.injected = 'sí'"
      document.body.append(script)
      document.body.insertAdjacentHTML("beforeend", "<img src='x' onerror='document.body.dataset.injected = 1'>")
    JS
    expect(violations).not_to be_empty
    expect(page).to have_no_css("body[data-injected]")
  end
end
