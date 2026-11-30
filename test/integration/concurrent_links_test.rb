require "test_helper"

# Links edited from both sides at once, through the whole stack: each
# request on its own thread and connection, committing for real. The links
# table and both sides' values end in step, whatever the order.
class ConcurrentLinksTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  teardown do
    ActionText::RichText.delete_all
    Link.delete_all
    Page.update_all(parent_id: nil)
    [ Session, Change, BulkTask, Field, View, Page, Member ].each(&:delete_all)
    ActiveRecord::FixtureSet.reset_cache
    ActiveRecord::FixtureSet.create_fixtures(self.class.fixture_paths.first, %w[members pages])
  end

  test "two members linking from either side at once keep both sides and the links table in step" do
    shop = create_shop
    jobs_of = shop.fields["Jobs"]
    browsers = [ members(:owner), members(:editor) ].map do |member|
      open_session.tap { it.post session_path, params: { email: member.email, password: SessionTestHelper::PASSWORD } }
    end

    6.times do |round|
      job, customer = round.even? ? [ shop.deck, shop.birch ] : [ shop.fence, shop.acme ]
      statuses = at_once(2) do |i|
        if i.zero?
          browsers[0].patch page_values_path(job, format: :json), params: { values: { shop.key("Customer") => [ customer.id ] } }, as: :json
        else
          other = job == shop.deck ? shop.fence : shop.deck
          browsers[1].patch page_values_path(customer, format: :json), params: { values: { jobs_of.key => { add: [ other.id ] } } }, as: :json
        end
        browsers[i].response.status
      end
      assert_equal [ 200 ], statuses.uniq, "round #{round}"
      assert_in_step(shop)
    end
  end

  private
    # Every line has its line back; every row's value is its lines in order;
    # each job has one customer.
    def assert_in_step(shop)
      lines = Link.pluck(:field_id, :from_id, :to_id)
      partner = { shop.fields["Customer"].id => shop.fields["Jobs"].id, shop.fields["Jobs"].id => shop.fields["Customer"].id }
      lines.each { |field, from, to| assert_includes lines, [ partner.fetch(field), to, from ] }
      [ [ shop.deck, "Customer" ], [ shop.fence, "Customer" ], [ shop.acme, "Jobs" ], [ shop.birch, "Jobs" ] ].each do |row, name|
        ids = Link.where(field_id: shop.fields[name].id, from_id: row.id).order(:position, :id).pluck(:to_id)
        assert_equal ids, Array(shop.value(row, name)), "#{row.title} #{name}"
      end
      [ shop.deck, shop.fence ].each { assert_operator Array(shop.value(it, "Customer")).size, :<=, 1 }
    end

    def at_once(count)
      gate = Queue.new
      threads = count.times.map do |i|
        Thread.new do
          gate.pop
          Rails.application.executor.wrap { yield i }
        end
      end
      count.times { gate << :go }
      threads.map(&:value)
    end
end
