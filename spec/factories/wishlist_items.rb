FactoryBot.define do
  factory :wishlist_item do
    household
    sequence(:name) { |n| "Deseo #{n}" }
  end
end
