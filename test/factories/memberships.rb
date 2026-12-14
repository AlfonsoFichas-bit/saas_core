FactoryBot.define do
  factory :membership do
    association :user
    association :organization
    role { "member" }
    state { "active" }
  end
end
