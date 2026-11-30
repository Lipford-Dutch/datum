require "test_helper"

# M15: the sample workspace, Jobs tracker. Built for an owner through the
# objects a member's clicks use, every computed value in it is what its
# inputs say; it is ordinary data the owner can change; and removing it
# leaves nothing behind.
class DemoTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @owner = members(:owner)
    travel_to Time.utc(2026, 11, 30, 15)
  end

  test "it builds the four tables under a Welcome page, linked both ways, with a few dozen made-up rows each" do
    welcome = Demo.new(@owner).build
    assert_equal [ "Welcome", nil ], [ welcome.title, welcome.parent_id ]
    assert_equal %w[Customers Jobs Tasks Materials], welcome.children.map(&:title)
    counts = welcome.children.to_h { [ it.title, it.live_rows.count ] }
    assert counts.values.all? { it.between?(30, 130) }, counts.inspect

    customers = rows("Customers")
    assert customers.all? { it["Phone"].match?(/\A555-01\d\d\z/) && it["Email"].end_with?("@example.com") && it["Address"].end_with?(", Sampleton") }
    jobs = rows("Jobs")
    assert jobs.all? { it["Customer"].size == 1 }
    jobs.each do |job|
      customer = customers.find { it["id"] == job["Customer"].first }
      assert_includes customer["Jobs"], job["id"], "the customer shows the job: the link from the other side"
    end
    assert_equal [ @owner ], %w[Welcome Jobs].map { Page.find_by(title: it).created_by }.uniq
    assert Change.where(page_id: jobs.first["id"], member: @owner).exists?, "the rows are logged as the owner's, like any edit"
  end

  test "every lookup, rollup and formula in it is right" do
    Demo.new(@owner).build
    customers = rows("Customers").index_by { it["id"] }
    jobs = rows("Jobs").index_by { it["id"] }
    materials = rows("Materials")

    materials.each { assert_equal (it["Qty"] * it["Unit cost"]).round(2), it["Cost"], it["Name"] }
    jobs.each_value do |job|
      cost = materials.select { it["Job"] == [ job["id"] ] }.sum { (it["Qty"] * it["Unit cost"]).round(2) }.round(2)
      assert_equal cost, job["Material cost"], job["Name"]
      assert_equal (job["Price"] - cost).round(2), job["Margin"], job["Name"]
      assert_equal [ customers.fetch(job["Customer"].first)["Phone"] ], job["Customer phone"], job["Name"]
    end
    customers.each_value do |customer|
      theirs = jobs.values.select { it["Customer"] == [ customer["id"] ] }
      # A sum of no jobs is blank, not 0.
      assert_equal [ theirs.any? ? theirs.sum { it["Price"] } : "blank" ], [ customer["Job total"] || "blank" ], customer["Name"]
    end
  end

  test "its money reads as money, computed or typed" do
    Demo.new(@owner).build
    shown = { "Jobs" => [ "Price", "Material cost", "Margin" ], "Materials" => [ "Unit cost", "Cost" ], "Customers" => [ "Job total" ] }
    shown.each do |table, names|
      fields = Page.find_by(title: table, kind: "table").fields.index_by(&:name)
      row = Page.find_by(title: table, kind: "table").live_rows.find { |r| names.all? { r.values[fields[it].key] } }
      names.each { assert_match(/\A\$[\d,]+\.\d\d\z/, fields[it].value_type.format(row.values[fields[it].key]), "#{table} #{it}") }
    end
  end

  test "its views: open jobs, a board by status, a calendar by start, a request form, and the Welcome page embeds the open jobs" do
    welcome = Demo.new(@owner).build
    table = Page.find_by(title: "Jobs", kind: "table")
    views = table.views.index_by(&:name)
    assert_equal [ "All rows", "Open jobs", "Jobs by status", "Calendar", "Job request" ], views.keys

    board = Views::Board.new(views["Jobs by status"], @owner)
    columns = board.columns.to_h { [ it.name, it.count ] }
    assert_equal [ "Requested", "Scheduled", "In progress", "Done", "No value" ], columns.keys
    assert_equal 40, columns.values.sum
    assert columns.except("No value").values.all?(&:positive?), columns.inspect

    november = Views::Calendar.new(views["Calendar"], @owner).rows(from: "2026-11-01", to: "2026-12-01")
    assert november.total.positive?
    open = Rows::Query.new(table, member: @owner, filters: views["Open jobs"].filters, sorts: views["Open jobs"].sorts).result
    assert_equal 40 - columns["Done"], open.total

    form = View::Form.new(views["Job request"])
    assert_equal [ "What needs doing?", "When would you like it started?" ], form.entries(public: true).map(&:label)
    assert_nil views["Job request"].form_token_digest, "its public link is off until someone switches it on"

    assert_equal [ views["Open jobs"] ], welcome.body.body.attachables.grep(View)
    assert_includes welcome.body.to_plain_text, "Everything here is sample data"
  end

  test "it is ordinary data: the owner changes a row and the computed values follow" do
    Demo.new(@owner).build
    material = Page.find(rows("Materials").first["id"])
    job = Page.find(material.values.fetch(key("Materials", "Job")).first)
    before = job.values[key("Jobs", "Material cost")]
    assert Rows::Write.new(@owner).update(material, { key("Materials", "Qty") => material.values[key("Materials", "Qty")] + 10 }).ok?
    unit = material.reload.values[key("Materials", "Unit cost")]
    assert_equal before + 10 * unit, job.reload.values[key("Jobs", "Material cost")]
  end

  test "its rule tells the owner when a job is marked Done, and only then" do
    Demo.new(@owner).build
    rule = Rule.sole
    assert_equal [ "Tell the owner when a job is done", "Jobs" ], [ rule.name, rule.table.title ]
    assert_empty Notification.where(kind: "rule"), "building it notifies nobody for the jobs already done"

    job = Page.find(rows("Jobs").find { it["Status"] != choice("Done") }["id"])
    assert Rows::Write.new(members(:editor)).update(job, { key("Jobs", "Status") => "Done" }).ok?
    run_rules
    assert_equal [ [ @owner.id, "#{job.title} is done." ] ], Notification.where(kind: "rule").pluck(:member_id, :message)
  end

  test "only an owner builds it, and only once" do
    assert_raises(Demo::Refused) { Demo.new(members(:editor)) }
    Demo.new(@owner).build
    error = assert_raises(Demo::Refused) { Demo.new(@owner).build }
    assert_equal "The sample workspace is already here. Remove it first to build it again.", error.message
  end

  test "removing it deletes everything it made in one step and leaves nothing behind" do
    counted = [ Page, Field, View, Link, Change, Notification, BulkTask, ActionText::RichText, Comment, Rule, RuleRun ]
    before = counted.to_h { [ it.name, it.count ] }
    index_before = search_entries

    Demo.new(@owner).build
    open_job = Page.find(rows("Jobs").find { it["Status"] != choice("Done") }["id"])
    Rows::Write.new(members(:editor)).update(open_job, { key("Jobs", "Status") => "Done" })
    run_rules
    assert_equal 1, Notification.where(kind: "rule").count, "the rule ran and told the owner"
    Page.find_by(title: "Tasks", kind: "table").trash(by: @owner) # a table already in the trash goes too
    Page.find_by(title: "Materials", kind: "table").move_to(parent: nil, by: @owner) # and one moved out from under Welcome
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
    jobs = Page.find_by(title: "Jobs", kind: "table")
    customers = Page.find_by(title: "Customers", kind: "table")
    notes = Page.add(created_by: members(:editor), parent: welcome, title: "Our notes")
    inner = Page.add(created_by: members(:editor), parent: notes, title: "Inner notes")
    added = Rows::Write.new(members(:editor)).create(jobs, { jobs.primary_field.key => "A job we added" }).row
    suppliers = Page.add_table(created_by: @owner, title: "Suppliers")
    client = add_field(suppliers, "Client", "link", { "table" => customers.id, "many" => false })
    phone = add_field(suppliers, "Client phone", "lookup", { "link" => client.key, "field" => key("Customers", "Phone") })
    Views::Edit.new(@owner, jobs).create("name" => "Mine")
    shown = Page.add(created_by: @owner, title: "Dashboard")
    sgid = Page.find_by(title: "Jobs", kind: "table").views.first.attachable_sgid
    shown.update_body(%(<action-text-attachment sgid="#{sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>),
      version: shown.body_version, session: Data.define(:member, :id).new(member: @owner, id: nil))

    plan = Demo::Removal.new(@owner).plan
    assert_equal [ "Our notes" ], plan.moving.map(&:name)
    assert_equal [ { table: "Jobs", count: 1, names: [ "A job we added" ] } ], plan.added_rows
    assert_equal [ "Client in Suppliers" ], plan.links.map(&:name)
    assert_equal [ "Client phone in Suppliers" ], plan.readers.map(&:name)
    assert_equal [ "the field Suppliers on Customers", "the view Mine on Jobs" ], plan.with_tables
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
    assert Page.exists?(suppliers.id), "their table is kept"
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

    def choice(name) = Page.find_by(title: "Jobs", kind: "table").fields.find { it.name == "Status" }.value_type.choices.find { it["name"] == name }["id"]

    def search_entries = ActiveRecord::Base.connection.select_value("SELECT count(*) FROM search_index")
end
