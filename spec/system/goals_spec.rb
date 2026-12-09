require "rails_helper"

RSpec.describe "Goals", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "goals@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  it "crea una meta de ahorro desde la barra lateral (US-0401)" do
    sign_in
    within("aside") { click_link I18n.t("navigation.goals") }
    expect(page).to have_current_path(goals_path)
    click_link I18n.t("goals.index.new"), match: :first
    expect(page).to have_current_path(new_goal_path)

    expect(page).to have_content(I18n.t("goals.form.kind_help.savings"))
    choose "Amortizar deuda", allow_label_click: true
    expect(page).to have_content(I18n.t("goals.form.kind_help.debt_payoff"))
    expect(page).to have_no_content(I18n.t("goals.form.kind_help.savings"))
    choose "Ahorro", allow_label_click: true
    fill_in "Nombre", with: "Fondo de emergencia"
    fill_in "Objetivo", with: "10.000"
    select "Alta", from: "Prioridad"
    click_button I18n.t("goals.form.submit")

    expect(page).to have_content(I18n.t("goals.create.success"))
    within("#" + ActionView::RecordIdentifier.dom_id(Goal.last)) do
      expect(page).to have_content("Fondo de emergencia")
      expect(page).to have_content("Ahorro · Alta")
      expect(page).to have_content("0,00 € de 10.000,00 €")
      expect(page).to have_content("En curso")
    end
  end

  it "pausa una meta desde su edición" do
    goal = create(:goal, household: household, name: "Viaje")
    sign_in
    visit edit_goal_path(goal)
    select "Pausada", from: "Estado"
    click_button I18n.t("goals.form.submit")

    expect(page).to have_content(I18n.t("goals.update.success"))
    expect(page).to have_css("##{ActionView::RecordIdentifier.dom_id(goal)}[data-status='paused']", text: "Pausada")
  end
end
