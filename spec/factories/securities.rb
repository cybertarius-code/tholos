FactoryBot.define do
  factory :security do
    household
    sequence(:name) { |n| "Valor #{n}" }
    kind { "etf" }
    currency { "EUR" }
  end
end
