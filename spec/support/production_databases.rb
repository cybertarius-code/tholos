# En test solo hay una base: las tablas de las que producción tiene aparte (cola y
# errores) se crean dentro de la transacción del ejemplo, y desaparecen con ella.
module ProductionDatabases
  def load_schema(name)
    ActiveRecord::Migration.suppress_messages { load Rails.root.join("db/#{name}_schema.rb") }
  end
end

RSpec.configure { |config| config.include ProductionDatabases }
