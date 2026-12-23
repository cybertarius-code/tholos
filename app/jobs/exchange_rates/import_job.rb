# Carga cada día los tipos de cambio del BCE (US-0606), a las 17:00 de Madrid
# (config/recurring.yml): se publican hacia las 16:00 los días laborables. Si el
# BCE o la red fallan, reintenta; si no lo consigue, siguen valiendo los tipos
# guardados y la carga del día siguiente rellena el hueco (hasta 90 días).
module ExchangeRates
  class ImportJob < ApplicationJob
    NETWORK_ERRORS = [ Ecb::Unavailable, Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError ].freeze

    retry_on(*NETWORK_ERRORS, wait: :polynomially_longer, attempts: 6)

    def perform
      count = Ecb.import!
      Rails.logger.info("[exchange_rates] #{count} tipos del BCE cargados")
    end
  end
end
