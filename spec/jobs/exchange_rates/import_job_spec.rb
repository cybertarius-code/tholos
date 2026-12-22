require "rails_helper"
require "fugit"

# Carga de los tipos del BCE (US-0606). Nunca sale a internet.
RSpec.describe ExchangeRates::ImportJob do
  include ActiveJob::TestHelper

  let(:xml) { file_fixture("ecb.xml").read }

  def ecb_responds(body, response: Net::HTTPOK.new("1.1", "200", "OK"))
    allow(response).to receive(:body).and_return(body)
    allow(Net::HTTP).to receive(:start).and_return(response)
  end

  def rates
    ExchangeRate.order(:currency, :date).pluck(:currency, :date, :rate)
  end

  it "guarda los tipos publicados; repetirlo no duplica y corrige los que cambian" do
    ecb_responds(xml)
    2.times { described_class.perform_now }
    expect(rates).to eq([ [ "JPY", Date.new(2027, 1, 14), 172.10 ], [ "JPY", Date.new(2027, 1, 15), 172.84 ],
                          [ "USD", Date.new(2027, 1, 14), 1.0712.to_d ], [ "USD", Date.new(2027, 1, 15), 1.069.to_d ] ])

    ecb_responds(xml.sub("1.0690", "1.0700"))
    described_class.perform_now
    expect(ExchangeRate.find_by!(currency: "USD", date: Date.new(2027, 1, 15)).rate).to eq(1.07.to_d)
  end

  it "rellena los días que faltan y conserva los anteriores al fichero" do
    create(:exchange_rate, date: Date.new(2026, 10, 1))
    create(:exchange_rate, date: Date.new(2027, 1, 15))
    ecb_responds(xml)
    described_class.perform_now

    expect(ExchangeRate.where(currency: "USD").order(:date).pluck(:date)).to eq([ Date.new(2026, 10, 1), Date.new(2027, 1, 14), Date.new(2027, 1, 15) ])
  end

  it "un XML ilegible, vacío o con un tipo imposible no cambia nada" do
    create(:exchange_rate, date: Date.new(2027, 1, 15), rate: "1.5")

    [ "", "<html>mantenimiento", "<Envelope/>", xml.sub("172.10", "0"), xml.sub("172.10", "N/A"), xml.sub("2027-01-14", "ayer"), xml[0, 400] ].each do |body|
      ecb_responds(body)
      expect { described_class.perform_now }.to raise_error(ExchangeRates::Ecb::InvalidFeed)
    end
    expect(rates).to eq([ [ "USD", Date.new(2027, 1, 15), 1.5 ] ])
  end

  it "si falla la red o el BCE, se reintenta" do
    allow(Net::HTTP).to receive(:start).and_raise(Net::OpenTimeout)
    expect { described_class.perform_now }.to have_enqueued_job(described_class)

    ecb_responds("", response: Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable"))
    expect { described_class.perform_now }.to have_enqueued_job(described_class)
    expect(ExchangeRate.count).to eq(0)
  end

  it "el histórico se puede cargar desde una fecha" do
    ecb_responds(xml)

    expect(ExchangeRates::Ecb.import!(ExchangeRates::Ecb::HISTORY, since: Date.new(2027, 1, 15))).to eq(2)
    expect(ExchangeRate.distinct.pluck(:date)).to eq([ Date.new(2027, 1, 15) ])
  end

  it "está programado cada día a las 17:00 Europe/Madrid en producción" do
    task = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).dig("production", "import_exchange_rates")

    expect(task["class"]).to eq(described_class.name)
    expect(Fugit.parse(task["schedule"]).to_cron_s).to eq("0 17 * * * Europe/Madrid")
  end
end
