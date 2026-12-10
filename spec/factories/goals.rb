FactoryBot.define do
  factory :goal do
    household
    sequence(:name) { |n| "Meta #{n}" }
    kind { "savings" }
    target_cents { 1_000_000 }

    trait :sinking_fund do
      kind { "sinking_fund" }
      target_cents { 60_000 }
    end

    trait :debt_payoff do
      kind { "debt_payoff" }
    end
  end
end
