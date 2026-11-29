require "test_helper"

# An invite or reset token, once made and used through the whole stack, is
# in neither the log nor the database.
class LinkTokensTest < ActionDispatch::IntegrationTest
  DETAILS = { name: "Nina New", email: "nina@example.com", password: "correct horse battery",
              password_confirmation: "correct horse battery" }.freeze
  NEW_PASSWORD = { password: "a brand new password", password_confirmation: "a brand new password" }.freeze

  setup do
    @log = Rails.root.join("log/test.log")
    @log_start = File.size?(@log).to_i
  end

  test "invite and reset tokens never reach the log or the database" do
    sign_in_as members(:owner)
    post members_invites_path, params: { invite: { role: "editor" } }
    invite_token = token_from(flash[:link])
    post member_reset_link_path(members(:viewer))
    reset_token = token_from(flash[:link])
    sign_out

    get join_path(token: invite_token)
    assert_response :success
    post join_path, params: { token: invite_token, member: DETAILS }
    assert_redirected_to root_path
    sign_out

    get password_reset_path(token: reset_token)
    assert_response :success
    patch password_reset_path, params: { token: reset_token, member: NEW_PASSWORD }
    assert_redirected_to root_path

    log = File.binread(@log, nil, @log_start)
    assert_includes log, "/join?token=[FILTERED]", "the log was read"
    [ invite_token, reset_token ].each do |token|
      assert_not_includes log, token
      assert_not database_holds?(token), "the database holds #{token}"
    end
  end

  private
    def token_from(link)
      Rack::Utils.parse_query(URI(link).query).fetch("token")
    end

    def database_holds?(text)
      connection = ActiveRecord::Base.connection
      connection.tables.any? do |table|
        connection.select_rows("SELECT * FROM #{connection.quote_table_name(table)}").flatten.any? { it.to_s.include?(text) }
      end
    end
end
