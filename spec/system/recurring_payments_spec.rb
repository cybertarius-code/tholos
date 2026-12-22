require "rails_helper"

RSpec.describe "Recurring payments", type: :system do
  let(:password) { "password1234" }
  let(:user) { User.create_with_household!(email: "recurring@example.com", password: password) }
  let(:household) { Household.joins(:memberships).find_by!(memberships: { user_id: user.id }) }
  let!(:checking) { create(:account, household: household, name: "Corriente Sabadell") }
  let!(:savings) { create(:account, household: household, name: "Ahorro", kind: "savings") }
  let!(:visa) { create(:account, :credit_card, household: household, name: "Visa") }
  # Categorías por defecto del hogar
  let(:salary) { household.categories.find_by!(name: "Nómina") }

  def sign_in
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: password
    click_button I18n.t("sessions.new.submit")
    expect(page).to have_current_path(dashboard_path)
  end

  def open_form
    sign_in
    within("aside") { click_link I18n.t("navigation.recurring_payments") }
    expect(page).to have_current_path(recurring_payments_path)
    click_link I18n.t("recurring_payments.index.new")
    expect(page).to have_current_path(new_recurring_payment_path)
  end

  # La antelación por defecto es de 7 días: con la fecha fija, el 05/12 cae
  # dentro (se genera al guardar) y el 27/12 fuera, se ejecute cuando se ejecute
  it "da de alta una suscripción mensual (US-0201)" do
    travel_to Date.new(2026, 12, 4)
    open_form
    choose "Gasto", allow_label_click: true
    fill_in "Nombre", with: "Netflix"
    fill_in "Importe", with: "13,99"
    select "Cada mes", from: "Frecuencia"
    select "Visa (EUR)", from: "Cuenta"
    select "Suscripciones (general)", from: "Categoría"
    select "Suscripción", from: "Factura o suscripción"
    fill_in "Primer vencimiento", with: Date.new(2026, 12, 5)
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content(I18n.t("recurring_payments.create.success"))
    within("#" + ActionView::RecordIdentifier.dom_id(RecurringPayment.last)) do
      expect(page).to have_content("Netflix")
      expect(page).to have_content("−13,99 €")
      # El 05/12 cae en la antelación: se genera al guardar y vence el mes siguiente (US-0203)
      expect(page).to have_content("Vence el 5 ene 2027")
    end
  end

  it "da de alta la nómina: solo ofrece categorías de ingreso" do
    travel_to Date.new(2026, 12, 4)
    open_form
    choose "Ingreso", allow_label_click: true
    category = find_field("Categoría")
    expect(category).to have_css("optgroup[label='Nómina']:not([hidden])", visible: :all)
    expect(category).to have_no_css("optgroup[label='Suscripciones']:not([hidden])", visible: :all)
    expect(page).to have_no_field("Factura o suscripción")
    fill_in "Nombre", with: "Nómina"
    fill_in "Importe", with: "2.500"
    select "Corriente Sabadell (EUR)", from: "Cuenta"
    select "Nómina (general)", from: "Categoría"
    fill_in "Primer vencimiento", with: Date.new(2026, 12, 27)
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content(I18n.t("recurring_payments.create.success"))
    expect(page).to have_content("2.500,00 €")
    expect(RecurringPayment.last).to have_attributes(flow: "income", category_id: salary.id, next_due_on: Date.new(2026, 12, 27))
  end

  it "da de alta una transferencia: no pide categoría y no deja la misma cuenta en los dos lados" do
    open_form
    choose "Transferencia", allow_label_click: true
    expect(page).to have_no_field("Categoría")
    expect(page).to have_no_field("Factura o suscripción")
    fill_in "Nombre", with: "Ahorro mensual"
    fill_in "Importe", with: "300"
    select "Corriente Sabadell (EUR)", from: "Cuenta"
    select "Corriente Sabadell (EUR)", from: "Cuenta destino"
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content("debe ser distinta de la de origen")
    select "Ahorro (EUR)", from: "Cuenta destino"
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content(I18n.t("recurring_payments.create.success"))
    expect(page).to have_content("Corriente Sabadell → Ahorro")
  end

  it "edita el importe de un pago" do
    payment = create(:recurring_payment, household: household, account: checking, name: "Spotify")
    sign_in
    visit recurring_payments_path

    click_link "Spotify"
    fill_in "Importe", with: "11,99"
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content(I18n.t("recurring_payments.update.success"))
    expect(payment.reload.amount_cents).to eq(1_199)
  end

  it "pausa con un programado pendiente, lo deja, y reanuda desde la lista (US-0207)" do
    travel_to Date.new(2026, 12, 4)
    gym = household.recurring_payments.create!(name: "Gimnasio", flow: "expense", account_id: checking.id, amount_input: "40",
                                               frequency: "monthly", starts_on: Date.new(2026, 12, 6))
    gym.generate_scheduled!

    sign_in
    visit recurring_payments_path
    find("button[aria-label='#{I18n.t("recurring_payments.status_actions.paused_named", name: "Gimnasio")}']").click

    expect(page).to have_content(I18n.t("recurring_payments.statuses.edit.title.paused", name: "Gimnasio"))
    click_button I18n.t("recurring_payments.statuses.edit.keep.paused")

    expect(page).to have_content(I18n.t("recurring_payments.statuses.update.paused", name: "Gimnasio"))
    expect(page).to have_css("a[aria-current=page]", text: I18n.t("recurring_payments.index.tab.paused"))
    expect(gym.reload).to be_paused
    expect(gym.pending_scheduled.count).to eq(1)

    find("button[aria-label='#{I18n.t("recurring_payments.status_actions.active_named", name: "Gimnasio")}']").click
    expect(page).to have_content(I18n.t("recurring_payments.statuses.update.active", name: "Gimnasio"))
    expect(page).to have_css("a[aria-current=page]", text: I18n.t("recurring_payments.index.tab.active"))
    expect(gym.reload).to be_active
  end

  it "cancela tras confirmar y el pago pasa a Cancelados (US-0207)" do
    travel_to Date.new(2026, 12, 4)
    household.recurring_payments.create!(name: "HBO", flow: "expense", account_id: checking.id, amount_input: "9",
                                         frequency: "monthly", starts_on: Date.new(2026, 12, 20))

    sign_in
    visit recurring_payments_path
    accept_confirm do
      find("button[aria-label='#{I18n.t("recurring_payments.status_actions.cancelled_named", name: "HBO")}']").click
    end

    expect(page).to have_content(I18n.t("recurring_payments.statuses.update.cancelled", name: "HBO"))
    within("main") { expect(page).to have_content("HBO") }
    expect(page).to have_css("a[aria-current=page]", text: I18n.t("recurring_payments.index.tab.cancelled"))
    page.save_screenshot(Rails.root.join("tmp/capybara/recurring_cancelled.png").to_s) if ENV["SCREENSHOTS"]
  end

  it "el fin de la prueba solo se pide con la prioridad de prueba y el dashboard avisa (US-0208)" do
    travel_to Date.new(2026, 12, 7)
    open_form
    choose "Gasto", allow_label_click: true
    fill_in "Nombre", with: "Disney+"
    fill_in "Importe", with: "8,99"
    select "Visa", from: "Cuenta"
    expect(page).to have_no_field(I18n.t("activerecord.attributes.recurring_payment.trial_ends_on"))

    select I18n.t("recurring_payments.priorities.trial"), from: I18n.t("activerecord.attributes.recurring_payment.priority")
    fill_in I18n.t("activerecord.attributes.recurring_payment.trial_ends_on"), with: Date.new(2026, 12, 10)
    click_button I18n.t("recurring_payments.form.submit")

    expect(page).to have_content("Prueba hasta el 10/12")
    visit dashboard_path
    expect(page).to have_content("La prueba de Disney+ acaba en 3 días")
  end
end
