FactoryBot.define do
  factory :asset do
    household
    sequence(:name) { |n| "Bien #{n}" }
    category { "vehicle" }
    currency { "EUR" }
    purchase_price_cents { 1_200_000 }
  end
end
