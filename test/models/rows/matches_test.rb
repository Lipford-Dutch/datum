require "test_helper"

# #101: Find's matches. Each cell of the fields on screen whose shown text
# holds the term, in reading order (the view's places, then the fields left
# to right), read for the member as they see the view.
class Rows::MatchesTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @table = @jobs.table
    @viewer = members(:viewer)
    @keys = [ @jobs.name.key, @jobs.price.key, @jobs.status.key ]
  end

  def matches(term, member: @viewer, fields: @keys, **query)
    Rows::Matches.new(@table, member: member, term: term, fields: fields, **query).result
  end

  def cells(term, **options) = matches(term, **options).matches.map { [ it[:place], it[:row], it[:field] ] }

  test "matches are cells in reading order: by place in the view's order, then by field left to right" do
    gate = Rows::Write.new(members(:owner)).create(@table, @jobs.name.key => "Gate 1200", @jobs.price.key => "1200").row
    sorts = [ { "field" => @jobs.price.key, "direction" => "asc" } ]
    # Fence 450.50, Roof 1200, Gate 1200 (ties by position).
    assert_equal [ [ 1, @jobs.roof.id, @jobs.price.key ], [ 2, gate.id, @jobs.name.key ], [ 2, gate.id, @jobs.price.key ] ],
      cells("1200", sorts: sorts)
    assert_equal [ [ 2, gate.id, @jobs.price.key ], [ 2, gate.id, @jobs.name.key ] ],
      cells("1200", sorts: sorts, fields: [ @jobs.price.key, @jobs.name.key ]).last(2)
    assert_equal 3, matches("1200", sorts: sorts).total
  end

  test "rows and their places are the view's as the member reads it, private filter included" do
    open = [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]
    assert_equal [ [ 0, @jobs.roof.id, @jobs.status.key ] ], cells("open", filters: open)
    assert_equal [], cells("fence", filters: open)
  end

  test "money matches as shown and as plain digits" do
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.price.key => "5100" })
    [ "5,100", "5100", "$5,100", "$5,100.00", "5100.00" ].each do |term|
      assert_equal [ [ 0, @jobs.roof.id, @jobs.price.key ] ], cells(term), term
    end
    assert_equal [ [ 1, @jobs.fence.id, @jobs.price.key ] ], cells("450.5")
  end

  test "numbers and percents match as shown and as plain digits" do
    qty = add_field(@table, "Qty", "number")
    share = add_field(@table, "Share", "percent")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { qty.key => "12345", share.key => "12.5" })
    keys = [ qty.key, share.key ]
    assert_equal [ [ 0, @jobs.roof.id, qty.key ] ], cells("12,345", fields: keys)
    assert_equal [ [ 0, @jobs.roof.id, qty.key ] ], cells("12345", fields: keys)
    assert_equal [ [ 0, @jobs.roof.id, share.key ] ], cells("12.5%", fields: keys)
  end

  test "dates match as the grid shows them and in ISO form; times on the workspace's clock" do
    due = add_field(@table, "Due", "date")
    at = add_field(@table, "At", "date", { "include_time" => true })
    assert Workspace.current.change_time_zone("America/New_York", by: members(:owner))
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2027-02-08", at.key => "2026-12-21T04:30:00Z" })
    keys = [ due.key, at.key ]
    [ "Feb 8, 2027", "feb 8", "2027-02-08" ].each { assert_equal [ [ 0, @jobs.roof.id, due.key ] ], cells(it, fields: keys), it }
    [ "Dec 20, 2026", "2026-12-20 23:30", "11:30 PM" ].each { assert_equal [ [ 0, @jobs.roof.id, at.key ] ], cells(it, fields: keys), it }
    assert_equal [], cells("2026-12-21", fields: keys)
  ensure
    Current.time_zone = nil
  end

  test "choices, people and files match by name; a checkbox is not searched" do
    tags = add_field(@table, "Tags", "multi_select", { choices: %w[Urgent Outdoor] })
    owner = add_field(@table, "Owner", "person")
    done = add_field(@table, "Checked", "checkbox")
    files = add_field(@table, "Files", "attachment")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "site-plan.pdf")
    Rows::Write.new(members(:owner)).update(@jobs.fence, { tags.key => [ "Outdoor" ], owner.key => members(:editor).id,
      done.key => true, files.key => [ blob.signed_id ] })
    keys = @keys + [ tags.key, owner.key, done.key, files.key ]
    assert_equal [ [ 1, @jobs.fence.id, tags.key ] ], cells("outdoor", fields: keys)
    assert_equal [ [ 1, @jobs.fence.id, owner.key ] ], cells(members(:editor).name, fields: keys)
    assert_equal [ [ 1, @jobs.fence.id, files.key ] ], cells("site-plan", fields: keys)
    assert_equal [ [ 0, @jobs.roof.id, @jobs.status.key ] ], cells("Open", fields: keys)
    assert_equal [], cells("yes", fields: keys)
    assert_equal [], cells("true", fields: keys)
  end

  test "only the fields given are searched, never a hidden one" do
    notes = add_field(@table, "Notes", "long_text")
    Rows::Write.new(members(:owner)).update(@jobs.fence, { notes.key => "Wooden garden fence" })
    assert_equal [], cells("garden")
    assert_equal [ [ 1, @jobs.fence.id, notes.key ] ], cells("garden", fields: @keys + [ notes.key ])
    assert_equal [], cells("garden", fields: [ "nope", 12 ])
  end

  test "case and accents are ignored" do
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.name.key => "Café Roof" })
    [ "cafe", "CAFÉ", "Cafe roof" ].each { assert_equal [ [ 0, @jobs.roof.id, @jobs.name.key ] ], cells(it), it }
  end

  test "links match their rows' titles; lookups, rollups and formulas their shown value" do
    shop = create_shop
    @table = shop.customers
    write_values(shop, shop.birch, { "Customer name" => "Birch Homes" })
    keys = %w[Customer\ name Phone Jobs Total].map { shop.key(it) }
    assert_equal [ [ 0, shop.acme.id, shop.key("Jobs") ] ], cells("deck", fields: keys)
    assert_equal [ [ 0, shop.acme.id, shop.key("Total") ] ], cells("150", fields: keys)

    @table = shop.jobs
    keys = %w[Job\ name Customer Customer\ phone Amount].map { shop.key(it) }
    assert_equal [ [ 0, shop.deck.id, shop.key("Customer") ], [ 1, shop.fence.id, shop.key("Customer") ] ], cells("acme", fields: keys)
    assert_equal [ [ 0, shop.deck.id, shop.key("Customer phone") ], [ 1, shop.fence.id, shop.key("Customer phone") ] ], cells("0100", fields: keys)
    assert_equal [ [ 0, shop.deck.id, shop.key("Amount") ] ], cells("50.00", fields: keys)
  end

  test "a value the member may not see never matches" do
    shop = create_shop
    Sharing.new(members(:owner), shop.customers).restrict
    @table = shop.jobs
    keys = %w[Job\ name Customer Customer\ phone Amount].map { shop.key(it) }
    assert_equal [], cells("acme", member: members(:editor), fields: keys)
    assert_equal [], cells("0100", member: members(:editor), fields: keys)
    assert_equal [ [ 0, shop.deck.id, shop.key("Customer") ] ], cells("acme", member: members(:owner), fields: keys).first(1)
    assert_raises(Access::Denied) { Rows::Matches.new(shop.customers, member: members(:editor), term: "acme", fields: []).result }
  end

  test "places in a grouped view count in the groups' order" do
    group_by = { "field" => @jobs.status.key, "direction" => "desc" }
    # Done (Fence) before Open (Roof).
    assert_equal [ [ 0, @jobs.fence.id, @jobs.name.key ], [ 1, @jobs.roof.id, @jobs.name.key ] ], cells("f", group_by: group_by, fields: [ @jobs.name.key ])
  end

  test "an empty term matches nothing, and more than LIMIT matches are cut there and say so" do
    assert_equal [ 0, false, [] ], matches("  ").deconstruct
    rows = Array.new(Rows::Matches::LIMIT + 5) { { @jobs.name.key => "Shed" } }
    Rows::Write.new(members(:owner)).create_rows(@table, rows)
    found = matches("shed")
    assert_equal [ Rows::Matches::LIMIT, true ], [ found.total, found.more ]
    assert_equal Rows::Matches::LIMIT, found.matches.size
  end
end
