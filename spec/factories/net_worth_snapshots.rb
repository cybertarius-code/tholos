FactoryBot.define do
  factory :net_worth_snapshot do
    household
    date { Date.new(2026, 11, 30) }
    currency { "EUR" }
    assets_cents { 1_000_000 }
    liabilities_cents { 0 }
    source { "manual" }
  end
end
