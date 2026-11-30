require "test_helper"

# A write naming thousands of rows in one link: a bounded number of
# statements, at most Rows::Write::LinkChanges::LIMIT changes in the write
# itself and the rest in a background task; and a busy database answers 503
# with a sentence, never a 500.
class LargeLinksTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  JOBS = 2_000

  setup do
    @shop = create_shop
    title = @shop.key("Job name")
    Rows::Write.new(members(:owner)).create_rows(@shop.jobs, Array.new(JOBS) { { title => "Job #{it}" } })
    @ids = @shop.jobs.live_rows.where("title LIKE 'Job %'").order(:position).pluck(:id)
  end

  test "linking 2,000 jobs to a customer makes 500 links at once in a few statements, and a task makes the rest" do
    statements = count_statements do
      @result = Rows::Write.new(members(:owner)).update(Page.find(@shop.birch.id), { @shop.key("Jobs") => @ids })
    end
    assert @result.ok?
    assert_operator statements, :<, 120, "statements in the write, however many rows it names"
    assert_equal Rows::Write::LinkChanges::LIMIT, Array(@shop.value(@shop.birch, "Jobs")).size
    task = @result.tasks.sole
    assert_equal JOBS - Rows::Write::LinkChanges::LIMIT, task.total

    perform_enqueued_jobs
    assert task.reload.finished?
    assert_equal @ids, Array(@shop.value(@shop.birch, "Jobs"))
    assert_equal JOBS, Link.where(field: @shop.fields["Customer"], to_id: @shop.birch.id).count
    assert_equal [ @shop.birch.id ], @shop.value(@shop.jobs.live_rows.find(@ids.last), "Customer")
  end

  test "a write that meets a busy database is tried once more, from the start" do
    tries = 0
    busy = ->(*) { tries += 1; raise ActiveRecord::StatementTimeout, "database is locked" }
    Page.singleton_class.alias_method(:real_transaction, :transaction)
    Page.define_singleton_method(:transaction, &busy)
    assert_raises(ActiveRecord::StatementTimeout) { Rows::Write.new(members(:owner)).update(@shop.deck, { @shop.key("Qty") => "9" }) }
    Page.singleton_class.alias_method(:transaction, :real_transaction)
    assert_equal Rows::Write::BUSY_TRIES, tries
    assert_equal 4, @shop.value(@shop.deck, "Qty")
  end

  test "a busy database answers 503 with a sentence, never a 500" do
    sign_in_as members(:owner)
    Rows::Write.prepend(Busy)
    patch page_values_path(@shop.deck, format: :json), params: { values: { @shop.key("Qty") => "9" } }, as: :json
    assert_response :service_unavailable
    assert_equal [ "The workspace is busy. Try again in a moment." ], response.parsed_body["errors"]
    assert_equal "1", response.headers["Retry-After"]
  ensure
    Busy.on = false
  end

  # Makes every row write meet a busy database while on.
  module Busy
    mattr_accessor :on, default: false

    def self.prepended(_) = (self.on = true)

    def update(...)
      raise ActiveRecord::StatementTimeout, "database is locked" if Busy.on

      super
    end
  end

  private
    def count_statements
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end
end
