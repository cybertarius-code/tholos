FactoryBot.define do
  factory :asset do
    household
    sequence(:name) { |n| "Bien #{n}" }
    category { "vehicle" }
    currency { "EUR" }
    purchase_price_cents { 1_200_000 }
  end
end

FactoryBot.define do
  factory :valuation do
    asset
    date { Date.new(2026, 12, 1) }
    value_cents { 1_000_000 }
  end
end
