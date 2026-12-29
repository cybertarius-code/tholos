module Alerts
  # El servidor de correo no responde: se reintenta durante unas horas
  module MailRetries
    extend ActiveSupport::Concern

    ERRORS = [ Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::SMTPServerBusy, Net::SMTPUnknownError ].freeze

    included do
      retry_on(*ERRORS, wait: :polynomially_longer, attempts: 8)
      # El usuario se borró entre medias
      discard_on ActiveJob::DeserializationError
    end
  end
end
