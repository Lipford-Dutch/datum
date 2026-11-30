require "test_helper"

# Link fields through the write path: both sides, the links table, one row
# or many, the trash and deleting for good.
class LinksTest < ActiveSupport::TestCase
  setup { @shop = create_shop }

  test "a link field comes with its partner, and a link shows from both sides" do
    jobs = @shop.fields["Jobs"]
    assert_equal "link", jobs.type
    assert_equal @shop.jobs.id, jobs.options["table"]
    assert_equal @shop.fields["Customer"].id, jobs.options["partner"]
    assert_equal jobs.id, @shop.fields["Customer"].reload.options["partner"]

    assert_equal [ @shop.acme.id ], @shop.value(@shop.deck, "Customer")
    assert_equal [ @shop.deck.id, @shop.fence.id ], @shop.value(@shop.acme, "Jobs")
    assert_equal [ [ @shop.deck.id, @shop.acme.id ] ], Link.where(field: @shop.fields["Customer"], from_id: @shop.deck.id).pluck(:from_id, :to_id)
    assert_equal [ @shop.deck.id, @shop.fence.id ], Link.where(field: jobs, from_id: @shop.acme.id).order(:position).pluck(:to_id)
  end

  test "editing from the other side moves a job that takes one customer" do
    write_values(@shop, @shop.birch, { "Jobs" => { "add" => [ @shop.deck.id ] } })

    assert_equal [ @shop.birch.id ], @shop.value(@shop.deck, "Customer")
    assert_equal [ @shop.fence.id ], @shop.value(@shop.acme, "Jobs")
    assert_equal [ @shop.deck.id ], @shop.value(@shop.birch, "Jobs")
  end

  test "removing a link removes it from both sides, and each side's change is logged" do
    assert_difference -> { Change.count }, 2 do
      write_values(@shop, @shop.deck, { "Customer" => { "remove" => [ @shop.acme.id ] } })
    end
    assert_nil @shop.value(@shop.deck, "Customer")
    assert_equal [ @shop.fence.id ], @shop.value(@shop.acme, "Jobs")
    assert_equal [ @shop.deck.id, @shop.fence.id ], Change.where(page_id: @shop.acme.id, field_key: @shop.key("Jobs")).last.old_value
  end

  test "a link takes only rows of its table, and one row when it takes one" do
    result = Rows::Write.new(members(:owner)).update(@shop.deck, { @shop.key("Customer") => [ @shop.fence.id ] })
    assert_equal [ "Customer takes rows of Customers: #{@shop.fence.id} is not one of them." ], result.problems
    result = Rows::Write.new(members(:owner)).update(@shop.deck, { @shop.key("Customer") => [ @shop.acme.id, @shop.birch.id ] })
    assert_equal [ "Customer takes one row." ], result.problems
  end

  test "pasted text links rows by title" do
    write_values(@shop, @shop.fence, { "Customer" => "birch homes" })
    assert_equal [ @shop.birch.id ], @shop.value(@shop.fence, "Customer")
  end

  test "a trashed row drops out of what links show and comes back when restored" do
    Rows::Write.new(members(:owner)).trash(Page.find(@shop.deck.id))
    assert_equal 100, total
    json = link_json(@shop.acme, "Jobs")
    assert_equal [ "Fence" ], json["rows"].map { it["title"] }

    Rows::Write.new(members(:owner)).restore(Page.find(@shop.deck.id))
    assert_equal 150, total
    assert_equal %w[Deck Fence], link_json(@shop.acme, "Jobs")["rows"].map { it["title"] }
  end

  test "a row deleted for good takes its links with it, and the other side follows" do
    deck = Page.find(@shop.deck.id)
    Rows::Write.new(members(:owner)).trash(deck)
    deck.reload.destroy_for_good(by: members(:owner))

    assert_equal 0, Link.where(to_id: @shop.deck.id).or(Link.where(from_id: @shop.deck.id)).count
    assert_equal [ @shop.fence.id ], @shop.value(@shop.acme, "Jobs")
    assert_equal 100, total
  end

  test "deleting a link field deletes its partner too" do
    Fields::Shape.new(members(:owner), @shop.jobs).delete(@shop.fields["Customer"])

    assert_not Field.exists?(@shop.fields["Jobs"].id)
    assert_nil @shop.value(@shop.acme, "Jobs")
    assert_equal 0, Link.count
  end

  test "a link to its own table has a partner there, and a row can link to another row of it" do
    parent = add_field(@shop.jobs, "Part of", "link", { "table" => @shop.jobs.id, "many" => false })
    partner = @shop.jobs.fields.reload.find { it.name == "Part of (from)" }
    assert_equal parent.id, partner.options["partner"]

    Rows::Write.new(members(:owner)).update(Page.find(@shop.fence.id), { parent.key => [ @shop.deck.id ] })
    assert_equal [ @shop.deck.id ], Page.find(@shop.fence.id).values[parent.key]
    assert_equal [ @shop.fence.id ], Page.find(@shop.deck.id).values[partner.key]

    assert Fields::Shape.new(members(:owner), @shop.jobs).delete(partner).ok?
    assert_not Field.exists?(parent.id)
    assert_nil Page.find(@shop.fence.id).values[parent.key]
  end

  test "a link field filters by having rows or not" do
    write_values(@shop, @shop.fence, { "Customer" => [] })
    rows = ->(op) { Rows::Query.new(@shop.jobs, member: members(:owner), filters: [ { "field" => @shop.key("Customer"), "op" => op } ]).result.rows.map(&:title) }
    assert_equal [ "Deck" ], rows.call("is_not_empty")
    assert_equal [ "Fence" ], rows.call("is_empty")
  end

  test "renaming one side leaves the other alone" do
    Fields::Shape.new(members(:owner), @shop.customers).rename(@shop.fields["Jobs"], "Work")
    assert_equal "Customer", @shop.fields["Customer"].reload.name
  end

  test "a link reads in the change log as linking rows, from both sides" do
    write_values(@shop, @shop.fence, { "Customer" => [ @shop.birch.id ] })
    assert_equal "Olive Owner linked Fence to Birch Homes and unlinked it from Acme Builders", sentence(@shop.fence, Access.new(members(:owner)))
    assert_equal "Olive Owner linked Birch Homes to Fence", sentence(@shop.birch, Access.new(members(:owner)))
    assert_equal "Olive Owner unlinked Acme Builders from Fence", sentence(@shop.acme, Access.new(members(:owner)))

    Sharing.new(members(:owner), @shop.customers).restrict
    assert_equal "Olive Owner linked Fence to 1 row you cannot see and unlinked it from 1 row you cannot see",
      sentence(@shop.fence, Access.new(members(:editor)))
  end

  private
    def sentence(row, access)
      row = Page.find(row.id)
      change = Change.where(page_id: row.id).order(:id).last
      Activity::Sentences.new(row, [ change ], access: access).for(change)
    end

    def total = @shop.value(@shop.acme, "Total")

    def link_json(row, name)
      row = Page.find(row.id)
      Rows::Json.row(row, row.parent.fields.to_a, access: Access.new(members(:owner)))[:values][@shop.key(name)]
    end
end
