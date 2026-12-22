FactoryBot.define do
  factory :security do
    household
    sequence(:name) { |n| "Valor #{n}" }
    kind { "etf" }
    currency { "EUR" }
  end
end

FactoryBot.define do
  factory :price do
    security
    date { Date.new(2026, 12, 1) }
    price_cents { 10_100 }
  end
end
