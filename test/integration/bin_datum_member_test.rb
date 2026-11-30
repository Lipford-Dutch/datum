require "test_helper"
require "open3"
require_relative "../../lib/datum/member_add"

# `bin/datum member add`. The rules are tested in-process through
# Datum::MemberAdd; one test runs the real command on a scratch database.
class BinDatumMemberTest < ActiveSupport::TestCase
  PASSWORD = "correct horse battery"

  test "adds a member that can sign in and prints one line" do
    status, out, err = member_add("#{PASSWORD}\n", "--name", "Ann Owner", "--email", "Ann@Example.com", "--role", "owner")

    assert_equal 0, status, err
    assert_equal "Added Ann Owner <ann@example.com> as owner.\n", out
    assert Member.sign_in(email: "ann@example.com", password: PASSWORD).owner?
  end

  test "a duplicate email exits 1" do
    status, out, err = member_add("#{PASSWORD}\n", "--name", "Eddie Again", "--email", "EDDIE@example.com", "--role", "viewer")

    assert_equal 1, status
    assert_empty out
    assert_equal "datum: Email is already used by a member.\n", err
  end

  test "a short password and an unknown role exit 1" do
    status, _, err = member_add("short\n", "--name", "Bo", "--email", "bo@example.com", "--role", "boss")

    assert_equal 1, status
    assert_match(/Password is too short/, err)
    assert_match(/Role must be owner, editor or viewer/, err)
    assert_not Member.exists?(email: "bo@example.com")
  end

  test "missing or unknown options exit 2 with the usage" do
    [ [ "--name", "Bo" ], [ "--name", "Bo", "--email", "b@example.com", "--role", "viewer", "--admin" ] ].each do |args|
      status, _, err = member_add("", *args)
      assert_equal 2, status
      assert_match(/Usage: bin\/datum member add/, err)
    end
  end

  test "the real command works against a scratch database and refuses a duplicate" do
    Dir.mktmpdir do |dir|
      env = { "DATUM_DATA" => dir, "RAILS_ENV" => "test" }
      _, err, status = Open3.capture3(env, "bin/rails", "db:schema:load", chdir: Rails.root)
      assert status.success?, err

      args = [ RbConfig.ruby, "bin/datum", "member", "add", "--name", "Ann", "--email", "ann@example.com", "--role", "owner" ]
      out, err, status = Open3.capture3(env, *args, stdin_data: "#{PASSWORD}\n", chdir: Rails.root)
      assert_equal 0, status.exitstatus, err
      assert_equal "Added Ann <ann@example.com> as owner.\n", out

      out, err, status = Open3.capture3(env, *args, stdin_data: "#{PASSWORD}\n", chdir: Rails.root)
      assert_equal 1, status.exitstatus
      assert_empty out
      assert_match(/Email is already used by a member/, err)
    end
  end

  private
    def member_add(stdin, *args)
      out, err = StringIO.new, StringIO.new
      status = Datum::MemberAdd.new(args, stdin: StringIO.new(stdin), stdout: out, stderr: err).run
      [ status, out.string, err.string ]
    end
end

# A password set on the command line is used exactly as typed, spaces and
# all, and the web sign-in form takes it unchanged. Neither strips it.
class BinDatumPasswordSpacesTest < ActionDispatch::IntegrationTest
  test "a password with surrounding spaces set by member add signs in through the form unchanged" do
    password = "  spaced out password  "
    out, err = StringIO.new, StringIO.new
    status = Datum::MemberAdd.new(%w[--name Sam --email sam@example.com --role viewer],
      stdin: StringIO.new("#{password}\n"), stdout: out, stderr: err).run
    assert_equal 0, status, err.string

    post session_path, params: { email: "sam@example.com", password: password.strip }
    assert_redirected_to new_session_path, "the stripped password is a different password"

    post session_path, params: { email: "sam@example.com", password: password }
    assert_redirected_to root_url
  end
end

# `bin/datum agent add` (M11): an agent for a person, and its token alone on standard output.
class BinDatumAgentTest < ActiveSupport::TestCase
  require_relative "../../lib/datum/agent_add"

  test "adds an agent with a token that works, printing only the token" do
    out, err = StringIO.new, StringIO.new
    status = Datum::AgentAdd.new(%w[--name Bot --owner OLIVE@example.com --role editor], stdout: out, stderr: err).run
    assert_equal 0, status, err.string
    token = out.string.strip
    assert_equal "Bot", Token.authenticate(token).member.name
    assert_match "Added the agent Bot for Olive Owner as editor", err.string
  end

  test "an unknown owner, a role above theirs, or missing options are refused" do
    out, err = StringIO.new, StringIO.new
    assert_equal 1, Datum::AgentAdd.new(%w[--name Bot --owner nobody@example.com --role viewer], stdout: out, stderr: err).run
    assert_equal 1, Datum::AgentAdd.new(%w[--name Bot --owner eddie@example.com --role owner], stdout: out, stderr: err).run
    assert_match "Role can be at most editor", err.string
    assert_equal 1, Datum::AgentAdd.new(%w[--name Bot --owner vera@example.com --role viewer], stdout: out, stderr: err).run
    assert_match "A viewer cannot have agents", err.string, "#54"
    assert_equal 2, Datum::AgentAdd.new(%w[--name Bot], stdout: out, stderr: err).run
    assert_empty out.string
    assert_not Member.exists?(name: "Bot")
  end
end
