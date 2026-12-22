FactoryBot.define do
  factory :holding do
    transient do
      household { association(:household) }
    end
    account { association(:account, household: household, kind: "investment") }
    security { association(:security, household: account.household, currency: account.currency) }
    household_id { account.household_id }
    currency { security.currency }
  end

  factory :trade do
    holding
    kind { "buy" }
    date { Date.new(2026, 12, 1) }
    quantity { 10 }
    amount_cents { 95_000 }
    fee_cents { 0 }
  end
end
