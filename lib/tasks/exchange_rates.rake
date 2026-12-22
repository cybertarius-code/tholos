namespace :exchange_rates do
  desc "Carga los tipos de cambio del BCE de los últimos 90 días (idempotente)"
  task import: :environment do
    puts "exchange_rates: #{ExchangeRates::Ecb.import!} tipos cargados"
  end

  desc "Carga el histórico del BCE desde una fecha (por defecto, todo desde 1999). Uso: bin/rails 'exchange_rates:backfill[2025-01-01]'"
  task :backfill, [ :since ] => :environment do |_task, args|
    since = args[:since].presence && Date.iso8601(args[:since])
    puts "exchange_rates: #{ExchangeRates::Ecb.import!(ExchangeRates::Ecb::HISTORY, since: since)} tipos cargados"
  end
end
