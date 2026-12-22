FactoryBot.define do
  factory :exchange_rate do
    currency { "USD" }
    date { Date.new(2027, 1, 15) }
    rate { "1.0690" }
  end
end
