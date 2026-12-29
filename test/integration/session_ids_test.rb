require "test_helper"
require "open3"

# New sessions' ids go on past any an earlier version gave out. Any migration
# after this one that rebuilds the sessions table must keep its place in
# sqlite_sequence, which SQLite starts again when a table is made anew.
class SessionIdsTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  FLOOR = 2**40
  BEFORE = { "0.4.0" => 20261221100000, "0.5.0" => 20261229100100 }.freeze

  setup { @scratch = Pathname.new(Dir.mktmpdir("datum-session-ids")) }
  teardown { FileUtils.rm_rf(@scratch) }

  BEFORE.each do |release, version|
    test "updating from #{release} ends every session, and new ids start past any before" do
      assert migrate(version).success?
      sign_in(id: 41, digest: release == "0.5.0")
      assert migrate.success?

      assert_equal 0, value("SELECT count(*) FROM sessions")
      assert_operator value("SELECT seq FROM sqlite_sequence WHERE name = 'sessions'"), :>=, FLOOR
      assert_operator sign_in, :>, FLOOR
    end
  end

  test "going back by undoing the migrations is refused and changes no session" do
    assert migrate.success?
    id = sign_in
    3.times { assert_not rails("db:rollback").success? }

    assert_equal id, value("SELECT id FROM sessions")
    assert_equal id, value("SELECT seq FROM sqlite_sequence WHERE name = 'sessions'")
  end

  private
    def migrate(version = nil) = rails("db:migrate", *("VERSION=#{version}" if version))

    # Development dumps the schema after migrating: SCHEMA sends it to the scratch folder.
    def rails(*command)
      env = { "RAILS_ENV" => "development", "SCHEMA" => @scratch.join("schema.rb").to_s, "DATUM_DATA" => @scratch.to_s }
      Bundler.with_original_env { Open3.capture3(env, RbConfig.ruby, "bin/rails", *command, chdir: Rails.root.to_s) }.last
    end

    def sign_in(id: nil, digest: true)
      now = Time.current.to_fs(:db)
      row = { id: id, member_id: 1, last_active_at: now, created_at: now, updated_at: now, secret_digest: ("d" if digest) }.compact
      value("INSERT INTO sessions (#{row.keys.join(", ")}) VALUES (#{row.map { "?" }.join(", ")}) RETURNING id", row.values)
    end

    def value(sql, binds = [])
      database = SQLite3::Database.new(@scratch.join("development.sqlite3").to_s)
      database.get_first_value(sql, binds)
    ensure
      database&.close
    end
end
