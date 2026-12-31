# Cada mañana avisa a healthchecks.io de que los jobs van bien, o de cuáles no
# (US-0708). Si nadie ejecuta este, el aviso llega por falta de señal.
module Monitoring
  class CheckJobsJob < ApplicationJob
    class Unavailable < StandardError; end

    retry_on Unavailable, Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError,
      wait: :polynomially_longer, attempts: 5 do |_job, error|
        # Sin quedar como job fallido: la falta de señal ya avisa
        Rails.logger.error("[monitoring] sin aviso a healthchecks.io: #{error.class}")
      end

    def perform
      url = ENV["HC_JOBS_URL"].presence or return

      problems = Jobs.new(except: self.class.name).problems
      report(problems.any? ? "#{url}/fail" : url, problems.join("\n").presence || "ok")
    end

    private
      def report(url, body)
        uri = URI(url)
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 10) do |http|
          http.post(uri.request_uri, body, "Content-Type" => "text/plain; charset=utf-8")
        end
        raise Unavailable, "healthchecks.io respondió #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      end
  end
end
