# El mensaje de un error sin los datos que pueda citar (US-0708). PostgreSQL añade
# en las líneas siguientes la fila entera (importe, comercio y nota), y tanto él como
# Ruby citan en la primera el valor que no han podido leer:
#   invalid input syntax for type bigint: "Mercadona"
#   value "99999999999999999999" is out of range for type bigint
#   99999999999999999999 is out of range for ActiveModel::Type::Integer with limit 8 bytes
module SafeErrorMessage
  HIDDEN = "[…]"

  def self.call(error)
    error.message.lines.first.to_s.strip
      .sub(/: ".*/, ": #{HIDDEN}")
      .sub(/\bvalue ".*?"/, "value #{HIDDEN}")
      .sub(/\A\S+(?= is out of range)/, HIDDEN)
  end
end
