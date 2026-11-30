require "test_helper"

# Each choice of a select has one of eight colors (docs/DESIGN.md §6): kept
# by clean_options, gray when missing or unknown, the least used for a new
# choice (the grid's "Add a choice" and import included), kept by a rename,
# on the board's columns and search's results, and in tokens.css with
# readable ink on it in both themes.
class ChoiceColorsTest < ActiveSupport::TestCase
  COLORS = Field::Types::Choices::COLORS

  setup do
    @table = Page.add_table(created_by: members(:owner), title: "Jobs")
    @shape = Fields::Shape.new(members(:owner), @table)
  end

  def colors(field) = field.reload.value_type.choices.map { [ it["name"], it["color"] ] }

  test "new choices without a color take the least used, in the listed order; a given color is kept" do
    status = add_field(@table, "Status", "single_select", { choices: [ "To do", { "name" => "Doing", "color" => "blue" }, "Done", "Held" ] })
    assert_equal [ [ "To do", "gray" ], [ "Doing", "blue" ], [ "Done", "red" ], [ "Held", "orange" ] ], colors(status)

    many = add_field(@table, "Tags", "multi_select", { choices: (1..10).map { "T#{it}" } })
    assert_equal COLORS + %w[gray red], colors(many).map(&:last), "after all eight, round again"
  end

  test "a color not in the list is refused with a sentence" do
    result = @shape.add(name: "Status", type: "single_select", options: { choices: [ { "name" => "Open", "color" => "teal" } ] })
    assert_equal [ "teal is not a choice color. Use one of gray, red, orange, yellow, green, blue, purple or pink." ], result.problems
  end

  test "a choice saved without a color, or with an unknown one, reads as gray, and keeps it when saved again" do
    status = add_field(@table, "Status", "single_select", { choices: %w[Open Done] })
    open, done = status.value_type.choices.map { it["id"] }
    status.update_column(:options, { "choices" => [ { "id" => open, "name" => "Open" }, { "id" => done, "name" => "Done", "color" => "teal" } ] })
    assert_equal [ [ "Open", "gray" ], [ "Done", "gray" ] ], colors(status)
    assert_equal %w[gray gray], status.as_json[:options]["choices"].map { it["color"] }, "sent with every choice"

    assert @shape.update_choices(status, [ { "id" => open, "name" => "Open" }, { "id" => done, "name" => "Done" }, "Held" ]).ok?
    assert_equal [ [ "Open", "gray" ], [ "Done", "gray" ], [ "Held", "red" ] ], colors(status)
  end

  test "renaming keeps a choice's color; giving one changes it" do
    status = add_field(@table, "Status", "single_select", { choices: %w[Open Done] })
    open, done = status.value_type.choices.map { it["id"] }
    assert @shape.update_choices(status, [ { "id" => open, "name" => "To do" }, { "id" => done, "name" => "Done", "color" => "green" } ]).ok?
    assert_equal [ [ "To do", "gray" ], [ "Done", "green" ] ], colors(status)
  end

  test "a choice added from the grid takes the least used color; one already there keeps its own" do
    status = add_field(@table, "Status", "single_select", { choices: [ { "name" => "Open", "color" => "red" }, { "name" => "Done", "color" => "gray" } ] })
    result = @shape.add_choice(status, "Waiting")
    assert_equal "orange", result.choice["color"]
    assert_equal "red", @shape.add_choice(status.reload, "open").choice["color"]
  end

  test "retyping between selects keeps the colors" do
    status = add_field(@table, "Status", "single_select", { choices: [ { "name" => "Open", "color" => "green" }, "Done" ] })
    result = @shape.retype(status, type: "multi_select")
    assert result.ok?, result.problems.to_sentence
    assert_equal [ [ "Open", "green" ], [ "Done", "gray" ] ], colors(status)
  end

  test "names from a form take the colors sent beside them, by name" do
    choices = Field::Types::Choices.from_lines("Open\nDone\n\nHeld", { "0" => { "name" => "done", "color" => "blue" }, "1" => "junk" })
    assert_equal [ "Open", { "name" => "Done", "color" => "blue" }, "Held" ], choices
  end

  test "an import's choices take colors as their values first come" do
    import = import_now("Name,Status\nRoof,Open\nGate,Done\nShed,Open\nDeck,Held\n",
      choices: { "columns" => { "1" => { "type" => "single_select" } } })
    status = import.table.fields.find_by(name: "Status")
    assert_equal [ [ "Open", "gray" ], [ "Done", "red" ], [ "Held", "orange" ] ], colors(status)
  end

  test "a board's columns carry their choice's color; No value has none" do
    jobs = create_jobs_table
    board = Views::Edit.new(members(:editor), jobs.table).create("layout" => "board").view
    assert_equal [ [ "Open", "gray" ], [ "Done", "red" ], [ "No value", nil ] ], Views::Board.new(board, members(:viewer)).columns.map { [ it.name, it.color ] }
  end

  test "a row found by a select's value comes with its choices, to draw as chips" do
    jobs = create_jobs_table
    item = Search.new(members(:editor)).find("done").rows.items.find { it.page == jobs.fence }
    assert_equal "Status", item.field
    assert_equal [ [ "Done", "red" ] ], item.choices.map { [ it["name"], it["color"] ] }
    assert_nil Search.new(members(:editor)).find("roof").rows.items.first.choices, "a title match has no choices"
  end

  test "tokens.css has every option color in light and both dark blocks, with ink readable on it, and grid.css a chip for each" do
    css = File.read(Tokens::PATH)
    system_dark = css[/prefers-color-scheme: dark\).*?\{.*?\{(.*?)\}/m, 1]
    grid = File.read(Rails.root.join("app/assets/stylesheets/grid.css"))
    COLORS.each do |color|
      %i[light dark].each do |theme|
        ratio = contrast(Tokens.color("ink", theme), Tokens.color("option-#{color}", theme))
        assert_operator ratio, :>=, 4.5, "ink on option-#{color} in #{theme}"
      end
      assert_equal Tokens.color("option-#{color}", :dark), system_dark[/--option-#{color}:\s*(#\h+)/, 1], "the system dark block's option-#{color}"
      assert_includes grid, ".chip--#{color} { background: var(--option-#{color}); }"
    end
  end

  private
    def contrast(a, b)
      high, low = [ luminance(a), luminance(b) ].sort.reverse
      (high + 0.05) / (low + 0.05)
    end

    def luminance(hex)
      r, g, b = hex.delete("#").scan(/../).map { it.to_i(16) / 255.0 }.map { it <= 0.03928 ? it / 12.92 : ((it + 0.055) / 1.055)**2.4 }
      0.2126 * r + 0.7152 * g + 0.0722 * b
    end
end
