FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "usuario#{n}@ejemplo.com" }
    password { "TestPassword123!" }
    password_confirmation { "TestPassword123!" }
  end
end
