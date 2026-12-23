FactoryBot.define do
  factory :categorization_rule do
    household
    pattern { "MERCADONA" }
    category { association :category, household: household unless counter_account_id || counter_account }
  end
end
