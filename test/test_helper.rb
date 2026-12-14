ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "factory_bot"

FactoryBot.definition_file_paths = [Rails.root.join("test/factories")]
FactoryBot.find_definitions

include FactoryBot::Syntax::Methods

class ActiveSupport::TestCase
  # Run tests in parallel with specified workers
  parallelize(workers: 1)

  # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
  # fixtures :all

  # Add more helper methods to be used by all tests, here...
end

class ActionDispatch::IntegrationTest
  include FactoryBot::Syntax::Methods
end
