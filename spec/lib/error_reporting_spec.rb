require "rails_helper"

# Los errores de producción (US-0708): qué se guarda y qué se envía por correo
RSpec.describe "Registro de errores" do
  include ActiveJob::TestHelper

  let(:subscriber) { SolidErrors::Subscriber.new }
  let(:mails) { ActionMailer::Base.deliveries }
  let!(:account) { create(:account) }

  before do
    load_schema(:errors)
    allow(SolidErrors).to receive_messages(send_emails: true, email_to: "operador@example.com", email_every_occurrence: false)
    Rails.error.subscribe(subscriber)
    mails.clear
  end

  after { Rails.error.unsubscribe(subscriber) }

  # Un error de verdad: PostgreSQL rechaza la fila y la cita entera en su mensaje
  def database_error(cents)
    Transaction.transaction(requires_new: true) do
      Transaction.insert!({ household_id: account.household_id, account_id: account.id, date: Date.current, payee: "Farmacia Sol",
        notes: "Receta privada", amount_cents: cents, currency: "EUR", status: "inventado" })
    end
  rescue ActiveRecord::StatementInvalid => error
    error
  end

  it "un error de PostgreSQL no deja importe, comercio ni nota en lo guardado ni en el correo" do
    error = database_error(-98_765)
    expect(error.message).to include("Farmacia Sol", "Receta privada", "98765")
    perform_enqueued_jobs { Rails.error.report(error, handled: false) }

    stored = SolidErrors::Error.all.map(&:attributes).to_json + SolidErrors::Occurrence.all.map(&:attributes).to_json
    sent = mails.sole.subject + mails.sole.parts.map { |part| part.body.decoded }.join
    [ stored, sent ].each do |text|
      expect(text).to include("ActiveRecord::CheckViolation", "transactions_status_check", "revision")
      expect(text).not_to match(/Farmacia Sol|Receta privada|98765|987,65/)
    end
    expect(sent).to include("/errores/")
  end

  it "el mismo error tres veces es un registro y un correo" do
    perform_enqueued_jobs { [ -100, -200, -300 ].each { |cents| Rails.error.report(database_error(cents), handled: false) } }
    expect(SolidErrors::Error.pluck(:message)).to match([ include("transactions_status_check") ])
    expect(SolidErrors::Occurrence.count).to eq(3)
    expect(mails.size).to eq(1)
  end

  it "guarda el error de un job, sin sus argumentos" do
    stub_const("FailingJob", Class.new(ApplicationJob) { def perform(_payee) = raise("roto") })
    expect { ActiveJob::Base.execute(FailingJob.new("Farmacia Sol").serialize) }.to raise_error("roto")
    context = SolidErrors::Occurrence.sole.context
    expect(context).to include("job" => "FailingJob", "revision" => "dev")
    expect(context.to_json).not_to include("Farmacia Sol")
  end

  it "parar un proceso o abortar una tarea no es un error" do
    [ SystemExit.new(1), Interrupt.new ].each { |error| Rails.error.report(error, handled: false) }
    expect(SolidErrors::Error.count).to eq(0)
  end

  it "el esquema de db/errors_schema.rb es el que espera la gema" do
    expect(SolidErrors.migrated?).to be true
  end
end
