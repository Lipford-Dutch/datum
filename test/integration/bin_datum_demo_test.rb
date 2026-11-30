require "test_helper"
require "open3"
require_relative "../../lib/datum/demo_command"
require_relative "../../lib/datum/member_password"

# M15: `bin/datum demo` and `demo remove`, and `bin/datum member password`
# for an owner who has lost theirs. In process through their classes; one
# test runs the real demo command on a scratch database.
class BinDatumDemoTest < ActionDispatch::IntegrationTest
  test "demo adds the sample workspace as the first owner, refuses a second, and demo remove deletes it" do
    status, out, err = demo
    assert_equal 0, status, err
    assert_match(/\AAdded the sample workspace for Olive Owner: Welcome, with Customers \(30 rows\), Jobs \(40 rows\), Tasks \(\d+ rows\), and Materials \(\d+ rows\)\.\n\z/, out)
    assert_equal [ 1, "datum: The sample workspace is already here. Remove it first to build it again.\n" ], demo.values_at(0, 2)

    jobs = Page.find_by(title: "Jobs", kind: "table")
    Rows::Write.new(members(:editor)).create(jobs, { jobs.primary_field.key => "A job we added" })
    status, out, err = demo("remove")
    assert_equal [ 1, "Rows added to Jobs: 1 (A job we added).\n" ], [ status, out ]
    assert_match "Add --delete-added-rows or --delete-links.", err
    assert Demo.present?
    assert_equal [ 0, "Rows added to Jobs: 1 (A job we added).\nDeleted the sample workspace for good.\n" ], demo("remove", "--delete-added-rows").first(2)
    assert_not Demo.present?
    assert_equal [ 0, "There is no sample workspace to remove.\n" ], demo("remove").first(2)
    assert_equal 1, demo("--owner", "eddie@example.com").first, "an editor is not an owner"
    assert_equal 2, demo("again").first
  end

  test "member password sets a lost owner password, signs out their sessions, and refuses a short one" do
    sign_in_as members(:owner)
    out, err = StringIO.new, StringIO.new
    status = Datum::MemberPassword.new(%w[--email OLIVE@example.com], stdin: StringIO.new("a brand new password\n"), stdout: out, stderr: err).run
    assert_equal 0, status, err.string
    assert_equal "Set a new password for Olive Owner <olive@example.com>. Their other sessions are signed out.\n", out.string
    get root_path
    assert_redirected_to new_session_path, "the old session is signed out"
    post session_path, params: { email: "olive@example.com", password: "a brand new password" }
    assert_redirected_to root_url

    assert_equal 1, Datum::MemberPassword.new(%w[--email olive@example.com], stdin: StringIO.new("short\n"), stdout: out, stderr: err).run
    assert_match "Password is too short", err.string
    assert_equal 1, Datum::MemberPassword.new(%w[--email nobody@example.com], stdin: StringIO.new("whatever it is\n"), stdout: out, stderr: err).run
    assert_equal 2, Datum::MemberPassword.new([], stdin: StringIO.new(""), stdout: out, stderr: err).run
  end

  test "the real demo command builds on a scratch database" do
    Dir.mktmpdir do |dir|
      env = { "DATUM_DATA" => dir, "RAILS_ENV" => "test" }
      _, err, status = Open3.capture3(env, "bin/rails", "db:schema:load", chdir: Rails.root)
      assert status.success?, err
      _, err, status = Open3.capture3(env, RbConfig.ruby, "bin/datum", "member", "add", "--name", "Ann", "--email", "ann@example.com",
        "--role", "owner", stdin_data: "correct horse battery\n", chdir: Rails.root)
      assert status.success?, err

      out, err, status = Open3.capture3(env, RbConfig.ruby, "bin/datum", "demo", chdir: Rails.root)
      assert_equal 0, status.exitstatus, err
      assert_match(/\AAdded the sample workspace for Ann: Welcome/, out)
    end
  end

  private
    def demo(*args)
      out, err = StringIO.new, StringIO.new
      [ Datum::DemoCommand.new(args, stdout: out, stderr: err).run, out.string, err.string ]
    end
end
