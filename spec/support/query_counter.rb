# Consultas que llegan a la base. Cada ejemplo corre dentro del executor, como una
# petición (rspec-rails >= 8.1.1), con una caché de consultas que dura todo el
# ejemplo: sin vaciarla, repetir una página contaría 0.
module QueryCounter
  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[ SCHEMA TRANSACTION ]) || payload[:cached] }
    ActiveRecord::Base.connection_pool.clear_query_cache
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end

RSpec.configure { |config| config.include QueryCounter }
