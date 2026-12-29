ENV["RAILS_ENV"] ||= "test"
# The suite expects the default UTC workspace time zone regardless of what
# the caller's shell sets; tests that exercise DATUM_TIME_ZONE set it themselves.
ENV.delete("DATUM_TIME_ZONE")
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/shared_test_helper"
require_relative "test_helpers/concurrency_test_helper"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/table_test_helper"
require_relative "test_helpers/cable_test_helper"
require_relative "test_helpers/activity_test_helper"
require_relative "test_helpers/computed_test_helper"
require_relative "test_helpers/api_test_helper"
require_relative "test_helpers/mcp_test_helper"
require_relative "test_helpers/webhook_test_helper"
require_relative "test_helpers/import_test_helper"
require_relative "test_helpers/rule_test_helper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end
