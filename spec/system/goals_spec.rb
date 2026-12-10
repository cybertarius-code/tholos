require "rails_helper"

RSpec.describe "Goals", type: :system do
  include ActionView::RecordIdentifier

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
    expect(page).to have_current_path(goal_path(goal))
    expect(page).to have_css("[data-state='paused']", text: "Pausada")
  end

  it "vincula una meta de amortización a un préstamo: solo ofrece tarjetas y préstamos (US-0402)" do
    create(:account, household: household, name: "Ahorro", kind: "savings")
    create(:account, household: household, name: "Préstamo coche", kind: "loan", opening_balance_cents: -800_000)
    sign_in
    visit new_goal_path

    expect(page).to have_no_field("Cuenta", exact: true)
    choose "Amortizar deuda", allow_label_click: true
    choose "Cuenta vinculada", allow_label_click: true
    account = find_field("Cuenta", exact: true)
    expect(account).to have_css("optgroup[label='Tarjetas y préstamos']:not([hidden])", visible: :all)
    expect(account).to have_no_css("optgroup[label='Efectivo y bancos']:not([hidden])", visible: :all)
    fill_in "Nombre", with: "Amortizar préstamo coche"
    select "Préstamo coche (EUR)", from: "goal_account_id"
    click_button I18n.t("goals.form.submit")

    expect(page).to have_content(I18n.t("goals.create.success"))
    expect(page).to have_content("sigue Préstamo coche")
    expect(page).to have_content("0,00 € de 8.000,00 €")
  end

  it "una hucha no ofrece la fuente del progreso y al cambiar de fuente avisa (US-0402)" do
    savings = create(:account, household: household, name: "Ahorro", kind: "savings")
    goal = create(:goal, household: household, name: "Fondo", progress_source: "account", account_id: savings.id)
    sign_in
    visit edit_goal_path(goal)

    expect(page).to have_no_content(I18n.t("goals.form.source_change.to_contributions", account: "Ahorro"))
    choose "Aportaciones", allow_label_click: true
    expect(page).to have_content(I18n.t("goals.form.source_change.to_contributions", account: "Ahorro"))
    choose "Hucha", allow_label_click: true
    expect(page).to have_no_content(I18n.t("activerecord.attributes.goal.progress_source"))
  end

  it "abre el detalle desde la galería: retrasada, con el ritmo y las pestañas (US-0403)" do
    travel_to Date.new(2026, 12, 10)
    create(:goal, household: household, name: "Entrada piso", target_cents: 3_000_000, starting_cents: 200_000,
                  starts_on: Date.new(2026, 1, 1), target_on: Date.new(2028, 1, 1))
    sign_in
    visit goals_path
    within("[data-state='behind']") { expect(page).to have_content("Retrasada") }
    click_link "Entrada piso"

    expect(page).to have_css("[data-figure='percent']", text: "6 %")
    expect(page).to have_css("[data-figure='pace']", text: "Ahorra ~2.202 €/mes")
    expect(page).to have_content(I18n.t("goals.show.behind_help"))
    click_link "Plan"
    expect(page).to have_css("a[aria-current='page']", text: "Plan")
    expect(page).to have_content(I18n.t("goals.tabs.plan.empty"))
  end

  it "aporta a una hucha a mano, enlaza un gasto como retirada y la borra (US-0406)" do
    checking = create(:account, household: household, name: "Corriente")
    create(:transaction, account: checking, amount_cents: -60_000, payee: "Mapfre", date: Date.current)
    fund = create(:goal, :sinking_fund, household: household, name: "Seguro del coche", target_cents: 60_000)
    sign_in
    visit goal_path(fund)

    fill_in "Importe", with: "600"
    click_button I18n.t("goals.tabs.contributions.submit")
    expect(page).to have_content(I18n.t("goals.contributions.create.success"))
    expect(page).to have_css("[data-figure='percent']", text: "100 %")
    expect(page).to have_css("[data-state='completed']")

    select "Mapfre", from: "Movimiento"
    click_button I18n.t("goals.tabs.contributions.submit")
    expect(page).to have_content("Retirada")
    expect(page).to have_css("[data-figure='percent']", text: "0 %")

    accept_confirm { find("button[aria-label^='Eliminar la aportación']", match: :first).click }
    expect(page).to have_content(I18n.t("goals.contributions.destroy.success"))
  end

  it "arma el plan de acción: añade, edita en línea y marca hecha una tarea (US-0404)" do
    goal = create(:goal, household: household, name: "Fondo de emergencia")
    sign_in
    visit goal_path(goal, pestana: "plan")

    fill_in "Tarea", with: "Transferir 500 €"
    select "Recurrente", from: "Tipo"
    click_button I18n.t("goals.tabs.plan.submit")
    expect(page).to have_content(I18n.t("goals.tasks.create.success"))
    task = GoalTask.last
    within("##{dom_id(task, :item)}") { expect(page).to have_content("Transferir 500 €\nRecurrente") }

    within("##{dom_id(task, :item)}") do
      click_link "Editar"
      fill_in "Tarea", with: "Transferir 600 €"
      click_button I18n.t("goals.tabs.plan.submit")
    end
    expect(page).to have_content(I18n.t("goals.tasks.update.success"))

    within("##{dom_id(task, :item)}") { click_button "Hecha" }
    expect(page).to have_css("##{dom_id(task, :item)}[data-status='done']", text: "Transferir 600 €")
    expect(task.reload).to have_attributes(name: "Transferir 600 €", status: "done", kind: "recurring")
  end

  it "marca hitos y los consigue con un clic (US-0405)" do
    goal = create(:goal, household: household, name: "Fondo de emergencia")
    sign_in
    visit goal_path(goal)
    click_link "Hitos"
    expect(page).to have_content(I18n.t("goals.tabs.milestones.empty"))

    fill_in "Hito", with: "Mitad del objetivo"
    fill_in "Fecha", with: Date.new(2027, 3, 1)
    click_button I18n.t("goals.tabs.milestones.submit")
    expect(page).to have_content(I18n.t("goals.milestones.create.success"))

    milestone = Milestone.last
    within("##{dom_id(milestone, :item)}") { click_button "Conseguido" }
    expect(page).to have_css("##{dom_id(milestone, :item)}[data-status='done']", text: "Mitad del objetivo\nConseguido")
  end

  it "la pestaña Huchas enseña solo las huchas y crea una nueva desde el estado vacío (US-0407)" do
    create(:goal, household: household, name: "Fondo de emergencia")
    sign_in
    visit goals_path
    click_link "Huchas"
    expect(page).to have_css("a[aria-current='page']", text: "Huchas")
    expect(page).to have_no_content("Fondo de emergencia")

    expect(page).to have_content(I18n.t("goals.funds.empty_title"))
    click_link I18n.t("goals.index.new_fund"), match: :first
    expect(page).to have_checked_field("Hucha", visible: :all)
    fill_in "Nombre", with: "Seguro del coche"
    fill_in "Objetivo", with: "600"
    click_button I18n.t("goals.form.submit")

    expect(page).to have_current_path(goals_path(tipo: "huchas"))
    within("[data-group='active']") { expect(page).to have_content("Seguro del coche") }
  end
end
