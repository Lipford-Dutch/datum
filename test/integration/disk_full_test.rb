require "test_helper"

# M15: when the disk is full, reading keeps working, a change answers 507
# with a sentence that says nothing was lost (never a bare 500), and owners
# see a banner. The database is made really full: PRAGMA max_page_count caps
# it, and it is filled until SQLite answers "database or disk is full", as
# it does on a full disk.
class DiskFullTest < ActionDispatch::IntegrationTest
  # SQLite rolls back the whole transaction a full disk interrupts, a test's
  # own too: these tests commit, and teardown puts the fixtures back.
  self.use_transactional_tests = false

  setup do
    @jobs = create_jobs_table
    @notes = add_field(@jobs.table, "Notes", "long_text")
    _, @token = create_agent(members(:owner), role: "editor")
    DiskFull.instance_variable_set(:@seen_at, nil)
  end

  teardown do
    every_connection { it.execute("PRAGMA max_page_count = 1073741823") }
    connection.execute("DROP TABLE IF EXISTS filler")
    DiskFull.instance_variable_set(:@seen_at, nil)
    ActionText::RichText.delete_all
    Page.update_all(parent_id: nil)
    [ Notification, Change, Link, BulkTask, Session, Share, Token, Field, View, Page, Workspace ].each(&:delete_all)
    connection.execute("DELETE FROM search_index")
    Member.where(kind: "agent").delete_all
    ActiveRecord::FixtureSet.reset_cache
    ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members pages])
  end

  test "reads go on, a change answers 507 with a sentence, and owners see a banner" do
    sign_in_as members(:owner)
    travel Session::TOUCH_EVERY + 1.second # so reading notes the session as active: a write that must not stop the read
    fill_the_disk

    get page_path(@jobs.table)
    assert_response :success
    assert_equal "Roof", api(:get, "/api/v1/rows/#{@jobs.roof.id}", token: @token)["data"]["title"], "an API read goes on, its token's last use unrecorded"

    long = "A note too long for the room that is left. " * 300 # needs new pages, as any change on a full disk does
    patch page_values_path(@jobs.roof), params: { values: { @notes.key => long } }, as: :json
    assert_response :insufficient_storage
    assert_equal [ DiskFull::SENTENCE ], response.parsed_body["errors"]
    body = api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Notes" => long } })
    assert_response :insufficient_storage
    assert_equal "The disk datum stores its data on is full. Free some space; nothing was lost.", body.dig("error", "message")
    patch page_body_path(pages(:handbook)), params: { page: { body: "<p>#{long}</p>", body_version: pages(:handbook).body_version } }
    assert_response :insufficient_storage, "a form's save is not redirected: what was typed stays in the page behind. #{response.body[0, 300]}"
    assert_equal DiskFull::SENTENCE, response.body

    get root_path
    assert_select ".flash--alert", /The disk datum stores its data on is full/
    assert_nil @jobs.roof.reload.value(@notes), "nothing was half written"
  end

  test "a rate limit that cannot be counted does not block a read" do
    link = Sharing.new(members(:owner), pages(:handbook)).create_link.token
    cache = Rails.cache
    Rails.cache = FullCache.new
    get public_link_page_path(token: link)
    assert_response :success
    assert_equal "Roof", api(:get, "/api/v1/rows/#{@jobs.roof.id}", token: @token)["data"]["title"]
    assert DiskFull.recent?
  ensure
    Rails.cache = cache
  end

  # A cache on a full disk: every count it is asked to keep fails as SQLite does.
  class FullCache < ActiveSupport::Cache::MemoryStore
    def increment(*) = raise(ActiveRecord::StatementInvalid, "SQLite3::FullException: database or disk is full")
    def write(*) = raise(ActiveRecord::StatementInvalid, "SQLite3::FullException: database or disk is full")
  end

  private
    def connection = ActiveRecord::Base.connection

    def every_connection(&)
      pool = ActiveRecord::Base.connection_pool
      held = []
      held << pool.checkout while pool.connections.size < pool.size # make them all
      pool.connections.each(&)
    ensure
      held&.each { pool.checkin(it) }
    end

    # Caps the database at its size, on every connection a request may use
    # (the cap is a connection's), and fills what free room it has left.
    def fill_the_disk
      pages = connection.select_value("PRAGMA page_count")
      every_connection { it.execute("PRAGMA max_page_count = #{pages}") }
      connection.execute("CREATE TABLE IF NOT EXISTS filler (data BLOB)")
      loop { connection.execute("INSERT INTO filler (data) VALUES (randomblob(4096))") }
    rescue ActiveRecord::StatementInvalid => error
      raise unless DiskFull.error?(error)
    end
end
