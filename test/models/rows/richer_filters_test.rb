require "test_helper"

# #77: filtering by linked rows, by "me", by relative dates, and by groups of
# filters any one of which may hold, the same through the grid's rows, the
# footer's summaries, boards, calendars, CSV exports and saved views.
class Rows::RicherFiltersTest < ActiveSupport::TestCase
  setup do
    @shop = create_shop
    @customer = @shop.fields["Customer"]
    @owner_field = add_field(@shop.jobs, "Owner", "person")
    @due = add_field(@shop.jobs, "Due", "date")
    @status = add_field(@shop.jobs, "Stage", "single_select", { choices: %w[Open Done] })
    @shop.fields.merge!("Owner" => @owner_field, "Due" => @due, "Stage" => @status)
    @board_view = View.create!(table: @shop.jobs, name: "By stage", layout: "board", group_by: { "field" => @status.key })
    write = Rows::Write.new(members(:owner))
    @gate = write.create(@shop.jobs, @shop.key("Job name") => "Gate", @customer.key => [ @shop.birch.id ]).row
    @shed = write.create(@shop.jobs, @shop.key("Job name") => "Shed").row
    write_values(@shop, @shop.deck, { "Owner" => members(:owner).id, "Stage" => "Open" })
    write_values(@shop, @shop.fence, { "Owner" => members(:editor).id, "Stage" => "Done" })
    write_values(@shop, @gate, { "Owner" => members(:editor).id, "Stage" => "Open" })
  end

  # Linked rows

  test "a link filters by the rows it links: any of them, or none" do
    assert_equal %w[Deck Fence], titles(filter(@customer, "has_any_of", [ @shop.acme.id ]))
    assert_equal %w[Deck Fence Gate], titles(filter(@customer, "has_any_of", [ @shop.acme.id.to_s, @shop.birch.id ]))
    assert_equal %w[Gate Shed], titles(filter(@customer, "has_none_of", [ @shop.acme.id ]))
    assert_equal %w[Shed], titles(filter(@customer, "is_empty"))
    assert_equal %w[], titles(filter(@customer, "has_any_of", [ 999_999_999 ])), "a row that is not there matches nothing"
  end

  test "a link filter takes row ids, one at least and at most a hundred" do
    [ [ "Acme Builders" ], [], nil, (1..101).to_a, [ 1.5 ] ].each do |value|
      error = assert_raises(Rows::Query::Invalid, value.inspect) { query(filters: filter(@customer, "has_any_of", value)) }
      assert_match(/\ACustomer (needs at least one row|is compared with rows by id|can be compared with at most 100 rows)/, error.problems.first)
    end
  end

  test "a member who may not view the linked table cannot filter by its rows, and learns nothing of them" do
    Sharing.new(members(:owner), @shop.customers).restrict
    sentences = [ @shop.acme.id, 999_999_999 ].map do |id|
      error = assert_raises(Rows::Query::Invalid) { query(member: members(:editor), filters: filter(@customer, "has_any_of", [ id ])) }
      error.problems
    end
    assert_equal [ [ "You cannot filter by Customer: it shows data you do not have access to." ] ] * 2, sentences, "the same whether the row is there or not"
    assert_no_match "Customers", sentences.flatten.join

    shown = Computed::Shown.new(Access.new(members(:editor)))
    assert_equal [], shown.field(@customer)[:operators]
    view = View.create!(table: @shop.jobs, name: "Acme's", layout: "grid",
      filters: [ { "any" => filter(@customer, "has_any_of", [ @shop.acme.id ]) + filter(@shop.fields["Price"], ">", 1) } ])
    assert_equal [], shown.view(view)[:filters], "a group on a field they may not see goes whole, ids and all"
  end

  test "a rule cannot compare a link with rows, nor a date with a relative date" do
    assert_equal %w[is_empty is_not_empty], @customer.value_type.rule_operators
    assert_not_includes @due.value_type.rule_operators, "within"
    assert_includes @due.value_type.operators, "within"
  end

  # Me

  test "me is whoever reads: one view shows each member their own rows" do
    view = View.create!(table: @shop.jobs, name: "My jobs", layout: "grid", filters: filter(@owner_field, "is", "me"))
    assert view.valid?
    assert_equal %w[Deck], titles(view.filters, member: members(:owner))
    assert_equal %w[Fence Gate], titles(view.filters, member: members(:editor))
    assert_equal %w[Fence Gate Shed], titles(filter(@owner_field, "is_not", "me"), member: members(:owner))
    assert_equal %w[Deck Fence Gate], titles(filter(@owner_field, "is_any_of", [ "me", members(:owner).id.to_s ]), member: members(:editor))
    assert_equal %w[Deck], titles(filter(@owner_field, "is", " ME "), member: members(:owner))
  end

  test "me with nobody reading: is me matches no row, is not me every row, and it is never refused" do
    link = Share.new_link(page: @shop.jobs, created_by: members(:owner)).tap(&:save!)
    rows = ->(filters) { Rows::Query.new(@shop.jobs, member: nil, access: Access.new(nil, link: link), filters: filters).result.rows.map(&:title).sort }
    assert_equal [], rows.(filter(@owner_field, "is", "me"))
    assert_equal %w[Deck Fence Gate Shed], rows.(filter(@owner_field, "is_not", "me")), "B24: nobody is me, so no row is mine"
    assert_equal %w[Deck], rows.(filter(@owner_field, "is_any_of", [ "me", members(:owner).id ]))
    assert_empty Rows::Query.new(@shop.jobs, member: nil, filters: filter(@owner_field, "is", "me")).problems
  end

  test "an agent's me is the person it works for (#98)" do
    agent = Member.add_agent(owner: members(:owner), name: "Helper", role: "editor")
    write_values(@shop, @shed, { "Owner" => agent.id })
    assert_equal %w[Deck], titles(filter(@owner_field, "is", "me"), member: agent)
    assert_equal titles(filter(@owner_field, "is", "me"), member: members(:owner)), titles(filter(@owner_field, "is", "me"), member: agent)
  end

  # Relative dates

  test "a date within a relative span of today, on the workspace's clock" do
    travel_to Time.utc(2026, 12, 16, 15) do # a Wednesday
      dates = { @shop.deck => "2026-12-15", @shop.fence => "2026-12-16", @gate => "2026-12-17", @shed => "2026-12-01" }
      dates.each { |row, day| write_values(@shop, row, { "Due" => day }) }
      {
        "today" => %w[Fence], "yesterday" => %w[Deck], "tomorrow" => %w[Gate],
        "this_week" => %w[Deck Fence Gate], "past_7_days" => %w[Deck Fence], "next_7_days" => %w[Fence Gate],
        "this_month" => %w[Deck Fence Gate Shed], "overdue" => %w[Deck Shed]
      }.each { |preset, expected| assert_equal expected, titles(filter(@due, "within", preset)), preset }

      Workspace.current.update!(week_start: 4) # weeks from Thursday
      assert_equal %w[Deck Fence], titles(filter(@due, "within", "this_week"))
    end
  end

  test "a time's day is the day at the workspace, not in UTC" do
    Workspace.current.update!(time_zone: "America/New_York")
    at = @shop.fields["Visit"] = add_field(@shop.jobs, "Visit", "date", { "include_time" => true })
    travel_to Time.utc(2026, 12, 16, 15) do
      write_values(@shop, @shop.deck, { "Visit" => "2026-12-16T03:00:00Z" }) # 22:00 on the 15th in New York
      write_values(@shop, @shop.fence, { "Visit" => "2026-12-16T06:00:00Z" }) # 01:00 on the 16th
      assert_equal %w[Deck], titles(filter(at, "within", "yesterday"))
      assert_equal %w[Fence], titles(filter(at, "within", "today"))
      assert_equal %w[Deck], titles(filter(at, "within", "overdue"))
    end
  end

  test "created and updated times, and a formula giving a date, take relative dates too" do
    created = add_field(@shop.jobs, "Added", "created_time")
    soon = add_field(@shop.jobs, "Follow up", "formula", { "formula" => "DATEADD({Due}, 1, \"days\")" })
    travel_to(Time.utc(2026, 12, 14, 12)) { write_values(@shop, @shop.deck, { "Due" => "2026-12-15" }) }
    travel_to Time.utc(2026, 12, 16, 12) do
      newer = Rows::Write.new(members(:owner)).create(@shop.jobs, @shop.key("Job name") => "Porch").row
      assert_equal [ newer.title ], titles(filter(created, "within", "today"))
      assert_equal %w[Deck], titles(filter(soon, "within", "today")), "Deck is due the 15th: following up the 16th"
    end
  end

  test "a relative date that is not one is refused, naming the ones there are" do
    error = assert_raises(Rows::Query::Invalid) { query(filters: filter(@due, "within", "last_year")) }
    assert_equal [ "Due takes a relative date: today, yesterday, tomorrow, this_week, past_7_days, next_7_days, this_month or overdue." ], error.problems
  end

  # Any of

  test "a group holds when any filter in it does; the list's items all hold" do
    open_or_cheap = { "any" => filter(@status, "is", "Open") + filter(@shop.fields["Price"], "<", 20) }
    assert_equal %w[Deck Gate], titles([ open_or_cheap ])
    assert_equal %w[Deck], titles([ open_or_cheap ] + filter(@customer, "has_any_of", [ @shop.acme.id ]))
    assert_equal %w[Deck Fence Gate], titles([ { "any" => filter(@owner_field, "is", "me") + filter(@customer, "has_any_of", [ @shop.birch.id ]) + filter(@status, "is", "Done") } ])
    assert_equal %w[Deck Fence Gate Shed], titles([]), "a plain list means what it always has"
  end

  test "groups go one level deep, hold one filter at least, and count towards the limit" do
    {
      [ { "any" => [] } ] => %(A group of filters is {"any": [filters]}: one filter or more, and no group inside another.),
      [ { "any" => [ { "any" => filter(@status, "is", "Open") } ] } ] => %(A group of filters is {"any": [filters]}: one filter or more, and no group inside another.),
      [ { "any" => filter(@status, "is", "Open"), "field" => @status.key } ] => %(A group of filters is {"any": [filters]}: one filter or more, and no group inside another.),
      [ { "any" => filter(@status, "is", "Open") * 15 } ] + filter(@status, "is", "Open") * 6 => "Filters: at most 20."
    }.each do |filters, sentence|
      error = assert_raises(Rows::Query::Invalid, filters.inspect) { query(filters: filters) }
      assert_includes error.problems, sentence
    end
    error = assert_raises(Rows::Query::Invalid) { query(filters: [ { "any" => filter(@status, "is", "Open") + filter(@due, "within", "someday") } ]) }
    assert_match "Due takes a relative date", error.problems.first
  end

  # The same everywhere

  test "summaries, boards, calendars and exports read the same filters" do
    filters = [ { "any" => filter(@owner_field, "is", "me") + filter(@customer, "has_any_of", [ @shop.birch.id ]) } ]
    summary = Rows::Query.new(@shop.jobs, member: members(:owner), filters: filters, summaries: {}).summary_result
    assert_equal 2, summary.total
    assert_equal 2, summary.summaries[@shop.key("Job name")][:value]

    @board_view.update!(filters: filters)
    board = Views::Board.new(@board_view, members(:owner))
    assert_equal({ "Open" => 2, "Done" => 0, "No value" => 0 }, board.columns.to_h { [ it.name, it.count ] })
    assert_equal %w[Gate], board.cards(@status.value_type.choices.first["id"]).rows.map(&:title).without("Deck")

    travel_to Time.utc(2026, 12, 16, 15) do
      write_values(@shop, @shop.deck, { "Due" => "2026-12-16" })
      write_values(@shop, @gate, { "Due" => "2026-12-20" })
      calendar = View.create!(table: @shop.jobs, name: "Due", layout: "calendar", date_field: @due.key,
        filters: [ { "any" => filter(@due, "within", "today") + filter(@owner_field, "is", "me") } ])
      result = Views::Calendar.new(calendar, members(:editor)).rows(from: "2026-12-01", to: "2027-01-01")
      assert_equal %w[Deck Gate], result.rows.map(&:title), "today's for anyone, and the editor's own"

      csv = Export::View.new(members(:editor), calendar).to_enum(:each).to_a.join
      assert_match "Deck", csv
      assert_match "Gate", csv
      assert_no_match "Shed", csv
    end
  end

  # Saved views

  test "a view keeps groups, adds and removes them whole, and fits them to its fields" do
    view = View.create!(table: @shop.jobs, name: "Mine or open", layout: "grid")
    group = { "any" => filter(@owner_field, "is", "me") + filter(@status, "is", "Open") }
    other = { "any" => filter(@owner_field, "is", "me") + filter(@status, "is", "Done") }
    view.apply("add_filters" => [ group, other ]).save!
    assert_equal [ group, other ], view.reload.filters
    view.apply("add_filters" => [ group ], "remove_filters" => [ other ]).save!
    assert_equal [ group ], view.reload.filters, "the same group is not doubled, and another is not mistaken for it"

    Fields::Shape.new(members(:owner), @shop.jobs).delete(@status)
    view.reload.fit_to_fields!
    assert_equal [ { "any" => filter(@owner_field, "is", "me") } ], view.reload.filters
    Fields::Shape.new(members(:owner), @shop.jobs).delete(@owner_field)
    view.reload.fit_to_fields!
    assert_equal [], view.reload.filters
  end

  private
    def filter(field, op, value = nil) = [ { "field" => field.key, "op" => op, "value" => value }.compact ]

    def query(member: members(:owner), **options) = Rows::Query.new(@shop.jobs, member: member, **options).result

    def titles(filters, member: members(:owner)) = query(member: member, filters: filters, limit: 500).rows.map(&:title).sort
end
