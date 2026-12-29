FactoryBot.define do
  factory :notification_preference do
    transient { membership { association :membership } }
    user { membership.user }
    household { membership.household }
    kind { "upcoming_payment" }
    days_before { 3 if kind == "upcoming_payment" }
    enabled { true }
  end
end
