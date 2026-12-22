require "test_helper"

# M15: the sample workspace, a small-business hub. Built for an owner
# through the objects a member's clicks use, every computed value in it is
# what its inputs say; it is ordinary data the owner can change; and
# removing it leaves nothing behind.
class DemoTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Makes the next build fail half way: its tables made, its views not.
  module Breaks
    mattr_accessor :once

    def build
      raise "the disk is full" if Breaks.once && !(Breaks.once = false)

      super
    end
  end
  Demo::Views.prepend(Breaks)

  setup do
    @owner = members(:owner)
    travel_to Time.utc(2026, 11, 30, 15)
  end

  test "it builds the three tables under a Welcome page, linked both ways, with a few dozen made-up rows each" do
    welcome = Demo.new(@owner).build
    assert_equal [ "Welcome", nil ], [ welcome.title, welcome.parent_id ]
    assert_equal %w[Customers Deals Tasks], welcome.children.map(&:title)
    counts = welcome.children.to_h { [ it.title, it.live_rows.count ] }
    assert counts.values.all? { it.between?(30, 130) }, counts.inspect

    customers = rows("Customers")
    assert customers.all? { it["Phone"].match?(/\A555-01\d\d\z/) && it["Email"].end_with?("@example.com") && it["Website"].match?(%r{\Ahttps://[a-z-]+\.example\.com\z}) }
    industries = Page.find_by(title: "Customers", kind: "table").fields.find { it.name == "Industry" }.value_type.choices
    assert_equal industries.map { it["id"] }.sort, customers.map { it["Industry"] }.uniq.sort, "the customers span every industry"
    assert_equal [ @owner.id, members(:editor).id ], customers.map { it["Account owner"] }.uniq, "the active owners and editors look after the accounts"
    deals = rows("Deals")
    assert deals.all? { it["Customer"].size == 1 }
    deals.each do |deal|
      customer = customers.find { it["id"] == deal["Customer"].first }
      assert_includes customer["Deals"], deal["id"], "the customer shows the deal: the link from the other side"
    end
    assert_equal [ @owner ], %w[Welcome Deals].map { Page.find_by(title: it).created_by }.uniq
    assert Change.where(page_id: deals.first["id"], member: @owner).exists?, "the rows are logged as the owner's, like any edit"
  end

  test "every lookup, rollup and formula in it is right" do
    Demo.new(@owner).build
    customers = rows("Customers").index_by { it["id"] }
    deals = rows("Deals").index_by { it["id"] }
    tasks = rows("Tasks")
    won, lost = choice("Deals", "Stage", "Won"), choice("Deals", "Stage", "Lost")

    deals.each_value do |deal|
      assert_equal deal["Value"] * deal["Probability"] / 100, deal["Weighted value"], deal["Name"]
      assert_equal [ customers.fetch(deal["Customer"].first)["Industry"] ], deal["Industry"], deal["Name"]
      assert_equal deal["Stage"] == won ? deal["Value"] : 0, deal["Won value"], deal["Name"]
      assert_equal deal["Stage"].in?([ won, lost ]) ? 0 : 1, deal["Open"], deal["Name"]
      theirs = tasks.select { it["Deal"] == [ deal["id"] ] }
      assert_equal theirs.count { !it["Done"] }, deal["Open tasks"], deal["Name"]
    end
    customers.each_value do |customer|
      theirs = deals.values.select { it["Customer"] == [ customer["id"] ] }
      # A sum of no deals is blank, not 0.
      assert_equal [ theirs.any? ? theirs.sum { it["Won value"] } : "blank" ], [ customer["Won value"] || "blank" ], customer["Name"]
      assert_equal [ theirs.any? ? theirs.sum { it["Open"] } : "blank" ], [ customer["Open deals"] || "blank" ], customer["Name"]
    end
    assert customers.values.any? { it["Won value"].to_d.positive? } && customers.values.any? { it["Open deals"].to_i > 1 }
  end

  test "its money reads as money, computed or typed, and its choices have colors of their own" do
    Demo.new(@owner).build
    shown = { "Deals" => [ "Value", "Weighted value", "Won value" ], "Customers" => [ "Won value" ] }
    shown.each do |table, names|
      fields = Page.find_by(title: table, kind: "table").fields.index_by(&:name)
      row = Page.find_by(title: table, kind: "table").live_rows.find { |r| names.all? { r.values[fields[it].key] } }
      names.each { assert_match(/\A\$[\d,]+\.\d\d\z/, fields[it].value_type.format(row.values[fields[it].key]), "#{table} #{it}") }
    end
    stages = Page.find_by(title: "Deals", kind: "table").fields.find { it.name == "Stage" }.value_type.choices
    assert_equal({ "Lead" => "gray", "Won" => "green", "Lost" => "red" }, stages.to_h { [ it["name"], it["color"] ] }.slice("Lead", "Won", "Lost"))
    assert_equal 6, stages.map { it["color"] }.uniq.size
  end

  test "its views: a board by stage first on Deals, a lead form, open tasks, a calendar, customers by industry, and the Welcome page embeds the board and the open tasks" do
    welcome = Demo.new(@owner).build
    deals = Page.find_by(title: "Deals", kind: "table")
    views = deals.views.ordered.index_by(&:name)
    assert_equal [ "Pipeline", "All rows", "New lead" ], views.keys, "Deals opens on its board"

    board = Views::Board.new(views["Pipeline"], @owner)
    columns = board.columns.to_h { [ it.name, it.count ] }
    assert_equal [ "Lead", "Qualified", "Proposal", "Negotiation", "Won", "Lost", "No value" ], columns.keys
    assert_equal 40, columns.values.sum
    assert columns.except("No value").values.all?(&:positive?), columns.inspect

    form = View::Form.new(views["New lead"])
    assert_equal [ "What can we help with?", "Tell us about your business, and how to reach you" ], form.entries(public: true).map(&:label)
    assert_nil views["New lead"].form_token_digest, "its public link is off until someone switches it on"

    tasks = Page.find_by(title: "Tasks", kind: "table")
    task_views = tasks.views.ordered.index_by(&:name)
    assert_equal [ "All rows", "Open tasks", "Calendar" ], task_views.keys
    open = Rows::Query.new(tasks, member: @owner, filters: task_views["Open tasks"].filters, sorts: task_views["Open tasks"].sorts).result
    assert_equal rows("Tasks").count { !it["Done"] }, open.total
    due = open.rows.map { it.values[key("Tasks", "Due")] }
    assert_equal due.sort, due, "soonest first"
    november = Views::Calendar.new(task_views["Calendar"], @owner).rows(from: "2026-11-01", to: "2026-12-01")
    december = Views::Calendar.new(task_views["Calendar"], @owner).rows(from: "2026-12-01", to: "2027-01-01")
    assert november.total.positive? && december.total.positive?, "tasks fall either side of today"

    by_industry = Page.find_by(title: "Customers", kind: "table").views.find_by(name: "By industry")
    assert_equal key("Customers", "Industry"), by_industry.group_by["field"]

    assert_equal [ views["Pipeline"], task_views["Open tasks"] ], welcome.body.body.attachables.grep(View)
    assert_includes welcome.body.to_plain_text, "Everything here is sample data"
  end

  test "it is ordinary data: the owner changes a deal and the computed values follow" do
    Demo.new(@owner).build
    deal = Page.find(rows("Deals").find { it["Stage"] == choice("Deals", "Stage", "Proposal") }["id"])
    customer = Page.find(deal.values.fetch(key("Deals", "Customer")).first)
    before = customer.values[key("Customers", "Won value")]
    value = deal.values[key("Deals", "Value")]
    assert Rows::Write.new(@owner).update(deal, { key("Deals", "Probability") => 80 }).ok?
    assert_equal value * 80 / 100, deal.reload.values[key("Deals", "Weighted value")]
    assert Rows::Write.new(@owner).update(deal, { key("Deals", "Stage") => "Won" }).ok?
    assert_equal before + value, customer.reload.values[key("Customers", "Won value")]
  end

  test "its rules: a won deal tells its owner, and what the lead form sends starts at Lead" do
    Demo.new(@owner).build
    assert_equal [ [ "Enquiries start as leads", "Deals" ], [ "Tell the owner when a deal is won", "Deals" ] ], Rule.order(:id).map { [ it.name, it.table.title ] }
    assert_empty Notification.where(kind: "rule"), "building it notifies nobody for the deals already won"

    deal = Page.find(rows("Deals").find { it["Stage"] != choice("Deals", "Stage", "Won") && it["Owner"] == members(:editor).id }["id"])
    assert Rows::Write.new(@owner).update(deal, { key("Deals", "Stage") => "Won" }).ok?
    run_rules
    assert_equal [ [ members(:editor).id, "#{deal.title} is won. Time to send the welcome pack." ] ], Notification.where(kind: "rule").pluck(:member_id, :message)

    deals = Page.find_by(title: "Deals", kind: "table")
    form = deals.views.find_by(name: "New lead")
    Views::Edit.new(@owner, deals).switch_on_form_link(form)
    sent = Forms::Submission.new(form.reload, member: nil).call({ key("Deals", "Name") => "A new website", key("Deals", "Enquiry") => "Pia at a bakery, 555-0150." })
    assert sent.ok?, sent.problems.inspect
    run_rules
    assert_equal choice("Deals", "Stage", "Lead"), sent.row.reload.values[key("Deals", "Stage")]
  end

  test "only an owner builds it, and only once" do
    assert_raises(Demo::Refused) { Demo.new(members(:editor)) }
    Demo.new(@owner).build
    error = assert_raises(Demo::Refused) { Demo.new(@owner).build }
    assert_equal "The sample workspace is already here. Remove it first to build it again.", error.message
  end

  test "a build that fails half way leaves nothing behind, its claim included, so the next one builds it" do
    Breaks.once = true
    assert_raises(RuntimeError) { Demo.new(@owner).build }
    assert_equal({}, Workspace.current.reload.demo)
    assert_not Page.exists?(title: "Welcome")
    assert Demo.new(@owner).build
    assert Demo.present?
  ensure
    Breaks.once = false
  end

  test "a build under way is claimed: another is refused while the claim is fresh, and a claim left by a build that died expires" do
    Workspace.current.update!(demo: { Demo::CLAIM => Time.current.iso8601(6) })
    error = assert_raises(Demo::Refused) { Demo.new(@owner).build }
    assert_equal Demo::ALREADY, error.message

    travel Demo::CLAIM_LASTS + 1.second
    assert Demo.new(@owner).build
    assert_not_includes Workspace.current.reload.demo.keys, Demo::CLAIM
  end

  test "removing it deletes everything it made in one step and leaves nothing behind" do
    counted = [ Page, Field, View, Link, Change, Notification, BulkTask, ActionText::RichText, Comment, Rule, RuleRun ]
    before = counted.to_h { [ it.name, it.count ] }
    index_before = search_entries

    Demo.new(@owner).build
    open_deal = Page.find(rows("Deals").find { it["Stage"] != choice("Deals", "Stage", "Won") }["id"])
    Rows::Write.new(members(:editor)).update(open_deal, { key("Deals", "Stage") => "Won" })
    run_rules
    assert_equal 1, Notification.where(kind: "rule").count, "the rule ran and told the deal's owner"
    Page.find_by(title: "Tasks", kind: "table").trash(by: @owner) # a table already in the trash goes too
    Page.find_by(title: "Customers", kind: "table").move_to(parent: nil, by: @owner) # and one moved out from under Welcome
    assert Demo.present?

    plan = Demo::Removal.new(@owner).plan
    assert_equal [ [], [], [], [], [] ], [ plan.moving, plan.added_rows, plan.links, plan.with_tables, plan.embeds ], "nothing of a member's"
    assert Demo::Removal.new(@owner).remove.ok?
    assert_not Demo.present?
    assert_equal before, counted.to_h { [ it.name, it.count ] }
    assert_equal index_before, search_entries
    assert_equal({}, Workspace.current.demo)
  end

  test "removing it keeps what members added: their pages move out, and their rows and links go only when ticked" do
    welcome = Demo.new(@owner).build
    deals = Page.find_by(title: "Deals", kind: "table")
    customers = Page.find_by(title: "Customers", kind: "table")
    notes = Page.add(created_by: members(:editor), parent: welcome, title: "Our notes")
    inner = Page.add(created_by: members(:editor), parent: notes, title: "Inner notes")
    added = Rows::Write.new(members(:editor)).create(deals, { deals.primary_field.key => "A deal we added" }).row
    invoices = Page.add_table(created_by: @owner, title: "Invoices")
    client = add_field(invoices, "Client", "link", { "table" => customers.id, "many" => false })
    phone = add_field(invoices, "Client phone", "lookup", { "link" => client.key, "field" => key("Customers", "Phone") })
    Views::Edit.new(@owner, deals).create("name" => "Mine")
    shown = Page.add(created_by: @owner, title: "Dashboard")
    sgid = deals.views.ordered.first.attachable_sgid
    shown.update_body(%(<action-text-attachment sgid="#{sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>),
      version: shown.body_version, session: Data.define(:member, :id).new(member: @owner, id: nil))

    plan = Demo::Removal.new(@owner).plan
    assert_equal [ "Our notes" ], plan.moving.map(&:name)
    assert_equal [ { table: "Deals", count: 1, names: [ "A deal we added" ] } ], plan.added_rows
    assert_equal [ "Client in Invoices" ], plan.links.map(&:name)
    assert_equal [ "Client phone in Invoices" ], plan.readers.map(&:name)
    assert_equal [ "the field Invoices on Customers", "the view Mine on Deals" ], plan.with_tables
    assert_equal [ "Dashboard" ], plan.embeds.map(&:name)

    refused = Demo::Removal.new(@owner).remove
    assert_equal [ "Tick deleting the 1 row added to the sample's tables, or the sample stays.",
      "Tick removing the 1 link field on your own tables that point into the sample, or the sample stays." ], refused.problems
    assert Demo.present?
    assert Page.exists?(added.id)
    assert_not Demo::Removal.new(@owner).remove(rows: true).ok?, "both ticks are needed"

    assert Demo::Removal.new(@owner).remove(rows: true, links: true).ok?
    assert_not Demo.present?
    assert_equal [ nil, notes.id ], [ notes.reload.parent_id, inner.reload.parent_id ], "their pages are kept, at the top level"
    assert_not Page.exists?(added.id)
    assert Page.exists?(invoices.id), "their table is kept"
    assert_not Field.exists?(client.id), "the link they ticked is gone"
    assert Field.exists?(phone.id), "a lookup through it stays, showing an error"
    assert Page.exists?(shown.id)
  end

  private
    # A table's rows as { "id", field name => stored value }.
    def rows(title)
      table = Page.find_by(title: title, kind: "table")
      fields = table.fields.to_a
      table.live_rows.order(:position).map { |row| fields.to_h { [ it.name, row.values[it.key] ] }.merge("id" => row.id) }
    end

    def key(table, name) = Page.find_by(title: table, kind: "table").fields.find { it.name == name }.key

    def choice(table, field, name)
      Page.find_by(title: table, kind: "table").fields.find { it.name == field }.value_type.choices.find { it["name"] == name }["id"]
    end

    def search_entries = ActiveRecord::Base.connection.select_value("SELECT count(*) FROM search_index")
end
