require "test_helper"

# #92: a select's choices sent as bare names (the API and MCP send the whole
# list) keep the choices the field already has of those names, ids and
# colors, so no row loses its value. A choice left out is still removed.
class ChoicesByNameTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @shape = Fields::Shape.new(members(:owner), @jobs.table)
    @status = @jobs.status
    @open, @done = @status.value_type.choices.map { it["id"] }
  end

  def choices = @status.reload.value_type.choices
  def status_of(row) = row.reload.values[@status.key]

  test "names the field already has keep their choices, so rows keep their values; a new name is added" do
    colors = choices.map { it["color"] }
    result = @shape.update_choices(@status, %w[Open Done Waiting])
    assert result.ok?, result.problems.to_sentence
    assert_equal [ @open, @done ], choices.first(2).map { it["id"] }
    assert_equal colors, choices.first(2).map { it["color"] }
    assert_equal %w[Open Done Waiting], choices.map { it["name"] }
    assert_not_includes [ @open, @done ], choices.last["id"]
    assert_equal @open, status_of(@jobs.roof)
    assert_equal @done, status_of(@jobs.fence)
  end

  test "a name is matched ignoring capitals and takes the capitals it was sent with" do
    assert @shape.update_choices(@status, [ "open", " DONE " ]).ok?
    assert_equal [ [ @open, "open" ], [ @done, "DONE" ] ], choices.map { [ it["id"], it["name"] ] }
    assert_equal @open, status_of(@jobs.roof)
  end

  test "a choice left out is still removed from every row" do
    assert @shape.update_choices(@status, %w[Open]).ok?
    assert_equal [ @open ], choices.map { it["id"] }
    assert_equal @open, status_of(@jobs.roof)
    assert_nil status_of(@jobs.fence)
  end

  test "a name beside the id it used to belong to is a new choice, never the same choice twice" do
    assert @shape.update_choices(@status, [ { "id" => @open, "name" => "Started" }, "Open", { "id" => @done, "name" => "Done" } ]).ok?
    ids = choices.map { it["id"] }
    assert_equal ids.uniq, ids
    assert_equal [ [ @open, "Started" ], [ @done, "Done" ] ], choices.values_at(0, 2).map { [ it["id"], it["name"] ] }
    assert_equal "Open", choices[1]["name"]
    assert_not_includes [ @open, @done ], choices[1]["id"]
    assert_equal @open, status_of(@jobs.roof)
  end

  test "the same name twice is still refused, and nothing changes" do
    result = @shape.update_choices(@status, %w[Open open Done])
    assert_not result.ok?
    assert_match "two choices called", result.problems.to_sentence
    assert_equal [ @open, @done ], choices.map { it["id"] }
  end

  test "a name is the same however its accents are encoded and whatever its capitals, in any language" do
    assert @shape.update_choices(@status, [ { "id" => @open, "name" => "Café" }, { "id" => @done, "name" => "Straße" } ]).ok?
    assert @shape.update_choices(@status, [ "Café".unicode_normalize(:nfd), "STRASSE" ]).ok?
    assert_equal [ @open, @done ], choices.map { it["id"] }
    assert_equal @open, status_of(@jobs.roof)
    assert_equal @done, status_of(@jobs.fence)
  end

  test "two choices that differ only by capitals each keep their own" do
    assert @shape.update_choices(@status, [ { "id" => @open, "name" => "Straße" }, { "id" => @done, "name" => "STRASSE" } ]).ok?
    assert @shape.update_choices(@status, %w[STRASSE Straße Neu]).ok?
    assert_equal [ [ @done, "STRASSE" ], [ @open, "Straße" ] ], choices.first(2).map { [ it["id"], it["name"] ] }
    assert_equal @open, status_of(@jobs.roof)
  end

  test "one id listed twice is refused, and nothing changes" do
    result = @shape.update_choices(@status, [ { "id" => @open, "name" => "X" }, { "id" => @open, "name" => "Y" }, "Done" ])
    assert_not result.ok?
    assert_match "listed twice", result.problems.to_sentence
    assert_equal [ [ @open, "Open" ], [ @done, "Done" ] ], choices.map { [ it["id"], it["name"] ] }
  end

  test "a choice removed in the field form and typed again in the same save is kept, with its rows" do
    assert @shape.update_choices(@status, [ { "id" => @open, "name" => "Open" }, "Done" ], shown: [ @open, @done ]).ok?
    assert_equal [ @open, @done ], choices.map { it["id"] }
    assert_equal @done, status_of(@jobs.fence)
  end

  test "a multi select keeps each row's choices by name too" do
    tags = add_field(@jobs.table, "Tags", "multi_select", { choices: %w[Urgent Outdoor] })
    urgent, outdoor = tags.value_type.choices.map { it["id"] }
    Rows::Write.new(members(:owner)).update(@jobs.roof, { tags.key => [ urgent, outdoor ] })
    assert @shape.update_choices(tags, %w[Outdoor Urgent Indoor]).ok?
    assert_equal [ urgent, outdoor ].sort, @jobs.roof.reload.values[tags.key].sort
  end
end
