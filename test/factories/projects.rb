FactoryBot.define do
  factory :project do
    sequence(:name) { |n| "Proyecto #{n}" }
    description { "Descripción del proyecto" }
    status { "active" }
    association :organization
  end
end
