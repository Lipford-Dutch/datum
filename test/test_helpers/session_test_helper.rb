# Signing in from integration tests, through the real sign-in form.
module SessionTestHelper
  PASSWORD = "correct horse battery".freeze

  def sign_in_as(member, password: PASSWORD)
    post session_path, params: { email: member.email, password: password }
    assert_redirected_to root_url, "could not sign in as #{member.email}"
  end

  def sign_out
    delete session_path
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include SessionTestHelper

  # The rate limits count in the cache; start every test from zero.
  setup { Rails.cache.clear }
end
