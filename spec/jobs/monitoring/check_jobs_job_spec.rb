require "rails_helper"

# El control diario de los jobs (US-0708). Nunca sale a internet.
RSpec.describe Monitoring::CheckJobsJob do
  include ActiveJob::TestHelper

  let(:requests) { [] }
  let(:response) { Net::HTTPOK.new("1.1", "200", "OK") }
  let(:http) { instance_double(Net::HTTP) }
  # La hora a la que lo lanza Solid Queue, un viernes
  let(:now) { Time.find_zone("Europe/Madrid").local(2027, 1, 15, 9, 0, 1) }

  before do
    load_schema(:queue)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("HC_JOBS_URL").and_return("https://hc-ping.com/abc")
    allow(Net::HTTP).to receive(:start).and_yield(http).and_return(response)
    allow(http).to receive(:post) { |path, body, _headers| requests << [ path, body ]; response }
    SolidQueue::RecurringTask.create_or_update_all(tasks)
    SolidQueue::RecurringTask.update_all(created_at: now - 30.days, updated_at: now - 30.days)
    travel_to now
  end

  # Las tareas de verdad: las de config/recurring.yml
  let(:tasks) do
    YAML.load_file(Rails.root.join("config/recurring.yml"), symbolize_names: true)[:production]
      .map { |key, options| SolidQueue::RecurringTask.from_configuration(key.to_s, **options) }
  end

  def due(key) = SolidQueue::RecurringTask.find_by!(key: key).previous_time

  def queue_job(name, **attributes)
    SolidQueue::Job.insert!({ queue_name: "default", class_name: name, arguments: { "arguments" => [ "Mercadona 45,90" ] }.to_json }.merge(attributes))
    SolidQueue::Job.last
  end

  def run_task(key, at: due(key), finished: true)
    job = queue_job("Task", finished_at: (at + 1.minute if finished))
    SolidQueue::RecurringExecution.insert!({ job_id: job.id, task_key: key, run_at: at, created_at: at })
  end

  def daily_tasks = %w[ generate_recurring_payments import_exchange_rates send_daily_alerts clear_solid_queue_finished_jobs ]

  it "si todo ha corrido, avisa de que va bien; lo semanal y lo mensual no tocaban" do
    daily_tasks.each { |key| run_task(key) }
    described_class.perform_now
    expect(requests).to eq([ [ "/abc", "ok" ] ])
  end

  it "una tarea sin ejecutar, o sin terminar, es un fallo" do
    (daily_tasks - %w[ send_daily_alerts import_exchange_rates ]).each { |key| run_task(key) }
    run_task("import_exchange_rates", finished: false)
    run_task("send_daily_alerts", at: due("send_daily_alerts") - 1.day)
    described_class.perform_now
    expect(requests).to eq([ [ "/abc/fail", "sin terminar: import_exchange_rates\nsin terminar: send_daily_alerts" ] ])
  end

  it "un job fallido es un fallo, con su clase y sin argumentos" do
    daily_tasks.each { |key| run_task(key) }
    2.times { SolidQueue::FailedExecution.insert!({ job_id: queue_job("Alerts::DeliverJob").id, error: { message: "Mercadona" }.to_json, created_at: now }) }
    described_class.perform_now
    expect(requests).to eq([ [ "/abc/fail", "fallidos: Alerts::DeliverJob (2)" ] ])
  end

  it "una tarea añadida o cambiada después de su última hora no cuenta, y desplegar sin cambios no la perdona" do
    daily_tasks.each { |key| run_task(key) unless key == "send_daily_alerts" }
    SolidQueue::RecurringTask.create_or_update_all(tasks)
    described_class.perform_now
    expect(requests.last).to eq([ "/abc/fail", "sin terminar: send_daily_alerts" ])

    # Al cambiarla, Solid Queue pone `updated_at` con el reloj de PostgreSQL, que travel_to no mueve
    tasks.find { |task| task.key == "send_daily_alerts" }.schedule = "every day at 2am Europe/Madrid"
    expect { SolidQueue::RecurringTask.create_or_update_all(tasks) }
      .to change { SolidQueue::RecurringTask.where("updated_at > ?", now - 30.days).pluck(:key) }.from([]).to([ "send_daily_alerts" ])
    SolidQueue::RecurringTask.where(key: "send_daily_alerts").update_all(updated_at: now - 1.hour)
    described_class.perform_now
    expect(requests.last).to eq([ "/abc", "ok" ])
  end

  it "si healthchecks.io falla, reintenta, y al final lo deja sin contar como job fallido" do
    daily_tasks.each { |key| run_task(key) }
    allow(Net::HTTP).to receive(:start).and_raise(Net::OpenTimeout)
    perform_enqueued_jobs { described_class.perform_later }
    expect(Net::HTTP).to have_received(:start).exactly(5).times
  end

  it "sin dirección configurada no hace nada" do
    allow(ENV).to receive(:[]).with("HC_JOBS_URL").and_return(nil)
    described_class.perform_now
    expect(Net::HTTP).not_to have_received(:start)
  end
end
