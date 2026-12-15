FactoryBot.define do
  factory :invitation do
    association :organization
    sequence(:email) { |n| "invitado#{n}@ejemplo.com" }
    role { "member" }
    expires_at { 72.hours.from_now }
    association :invited_by, factory: :user
  end
end
