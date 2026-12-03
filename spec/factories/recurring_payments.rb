FactoryBot.define do
  factory :recurring_payment do
    account
    household { account.household }
    sequence(:name) { |n| "Recurrente #{n}" }
    flow { "expense" }
    amount_cents { 1_399 }
    interval_unit { "month" }
    interval_count { 1 }
    starts_on { Date.new(2026, 12, 5) }

    trait :income do
      flow { "income" }
      amount_cents { 250_000 }
    end

    trait :transfer do
      flow { "transfer" }
      amount_cents { 30_000 }
      to_account { association :account, household: household, currency: account.currency }
    end
  end
end
