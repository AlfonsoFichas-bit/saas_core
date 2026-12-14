FactoryBot.define do
  factory :organization do
    sequence(:name) { |n| "Organización #{n}" }
    sequence(:slug) { |n| "organizacion-#{n}" }
    timezone { "America/Buenos_Aires" }
  end
end
