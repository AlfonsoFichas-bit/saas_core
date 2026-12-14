FactoryBot.define do
  factory :organization_setting do
    association :organization
    key { "locale" }
    value { "es" }
    value_type { "string" }
  end
end