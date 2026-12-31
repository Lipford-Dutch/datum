require "test_helper"

# Every field type, through the write path: a good value is stored and reads
# back the same, a bad one is refused with a sentence that names the field.
class FieldTypesTest < ActiveSupport::TestCase
  setup do
    @owner = members(:owner)
    @table = Page.add_table(created_by: @owner, title: "Everything")
    @write = Rows::Write.new(@owner)
  end

  # [ type, options, submitted, stored, formatted ]
  GOOD = [
    [ "text", {}, "  Site visit  ", "Site visit", "Site visit" ],
    [ "long_text", {}, "Line one\r\nLine two", "Line one\nLine two", "Line one\nLine two" ],
    [ "number", {}, "1,234.5", 1234.5, "1,234.5" ],
    [ "number", { decimals: 0 }, "2.5", 3, "3" ],
    [ "number", {}, 0.1, 0.1, "0.1" ],
    [ "number", {}, 0.30000000000000004, 0.3, "0.3" ],
    [ "number", {}, "1,234,567.89", 1234567.89, "1,234,567.89" ],
    [ "number", {}, "5.", 5, "5" ],
    [ "number", {}, "-12", -12, "-12" ],
    [ "currency", {}, "$1,200", 1200, "$1,200.00" ],
    [ "currency", { symbol: "€", decimals: 0 }, "€99.4", 99, "€99" ],
    [ "currency", {}, "-5.255", -5.26, "-$5.26" ],
    [ "currency", {}, "- $5", -5, "-$5.00" ],
    [ "currency", { symbol: "kr" }, "12.50 kr", 12.5, "kr12.50" ],
    [ "percent", {}, "12.5%", 12.5, "12.5%" ],
    [ "checkbox", {}, "yes", true, "Yes" ],
    [ "checkbox", {}, true, true, "Yes" ],
    [ "date", {}, "2026-11-29", "2026-11-29", "2026-11-29" ],
    [ "date", {}, "2026-11-29T23:30:00-05:00", "2026-11-29", "2026-11-29" ],
    [ "date", { include_time: true }, "2026-11-29T14:02", "2026-11-29T14:02:00Z", "2026-11-29 14:02" ],
    [ "date", { include_time: true }, "2026-11-29T10:02:00-04:00", "2026-11-29T14:02:00Z", "2026-11-29 14:02" ],
    [ "date", { include_time: true }, "2026-11-29T14:02:37", "2026-11-29T14:02:37Z", "2026-11-29 14:02:37" ],
    [ "url", {}, "example.com/jobs", "https://example.com/jobs", "https://example.com/jobs" ],
    [ "url", {}, "http://example.com", "http://example.com", "http://example.com" ],
    [ "email", {}, "sam@example.com", "sam@example.com", "sam@example.com" ],
    [ "phone", {}, "+1 (407) 555-0100 x12", "+1 (407) 555-0100 x12", "+1 (407) 555-0100 x12" ]
  ].freeze

  # [ type, options, submitted, sentence ]
  BAD = [
    [ "text", {}, "x" * 10_001, "Thing is longer than 10000 characters." ],
    [ "text", {}, { "nested" => 1 }, "Thing must be text." ],
    [ "number", {}, "twelve", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "1.2.3", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "1,5", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "12,34", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "1 000 000", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "1e-400", "Thing is too small to store." ],
    [ "number", {}, "Infinity", "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "number", {}, "1234567890123456", "Thing is too large." ],
    [ "number", {}, "-1e20", "Thing is too small." ],
    [ "number", {}, "0.1234567890123456", "Thing has more than 15 digits." ],
    [ "number", {}, true, "Thing is not a number: write it like 1234.5 or 1,234.5." ],
    [ "currency", {}, "£5", "Thing is not a number: write it like 1234.50, 1,234.50 or $1,234.50." ],
    [ "currency", {}, "$$5", "Thing is not a number: write it like 1234.50, 1,234.50 or $1,234.50." ],
    [ "percent", {}, "half", "Thing is not a number: write it like 12.5 or 12.5%." ],
    [ "checkbox", {}, "maybe", "Thing must be ticked or not (true or false)." ],
    [ "date", {}, "29/11/2026", "Thing must be a date, like 2026-11-29." ],
    [ "date", {}, "2026-02-30", "Thing must be a date, like 2026-11-29." ],
    [ "date", {}, "0000-12-31", "Thing must be a date, like 2026-11-29." ],
    [ "date", { include_time: true }, "noon", "Thing must be a date and time, like 2026-11-29 14:02." ],
    [ "date", { include_time: true }, "2026-02-30T10:00", "Thing must be a date and time, like 2026-11-29 14:02." ],
    [ "date", { include_time: true }, "2026-11-29T24:00", "Thing must be a date and time, like 2026-11-29 14:02." ],
    [ "date", { include_time: true }, "2026-11-29T23:60", "Thing must be a date and time, like 2026-11-29 14:02." ],
    [ "date", { include_time: true }, "0001-01-01T00:00+14:00", "Thing must be a date and time, like 2026-11-29 14:02." ],
    [ "url", {}, "javascript:alert(1)", "Thing must be a web address, like https://example.com." ],
    [ "url", {}, "ftp://example.com", "Thing must be a web address, like https://example.com." ],
    [ "email", {}, "sam at example", "Thing must be an email address, like sam@example.com." ],
    [ "phone", {}, "call me", "Thing must be a phone number, like +1 407 555 0100." ],
    [ "person", {}, "999999", "Thing must be a member of this workspace." ],
    [ "person", {}, "nobody@example.com", "Thing must be a member of this workspace." ],
    [ "attachment", {}, [ "not-a-signed-id" ], "Thing has a file that could not be found." ]
  ].freeze

  test "every type round-trips a good value" do
    GOOD.each_with_index do |(type, options, submitted, stored, formatted), index|
      field = add_field(@table, "Thing #{index}", type, options)
      row = @write.create(@table, field.key => submitted).row
      assert row, "#{type} #{submitted.inspect}"

      assert_equal stored, Page.find(row.id).values[field.key], "#{type} #{submitted.inspect} stored"
      assert_equal formatted, field.value_type.format(field.value_type.read(row)), "#{type} #{submitted.inspect} formatted"
      assert_equal stored, field.value_type.cast(field.value_type.input(stored)), "#{type}: what the form shows reads back the same"
    end
  end

  test "every type refuses a bad value with a sentence naming the field" do
    BAD.each do |type, options, submitted, sentence|
      field = Field.find_by(table: @table, name: "Thing") || add_field(@table, "Thing", type, options)
      Fields::Shape.new(@owner, @table).retype(field, type: type, options: options) unless field.type == type && field.options.slice(*options.keys.map(&:to_s)) == options.stringify_keys

      result = @write.create(@table, field.key => submitted)
      assert_equal [ sentence ], result.problems, "#{type} #{submitted.inspect}"
      assert_nil result.row
    end
    assert_empty @table.live_rows
  end

  test "single and multi select store choice ids and refuse a value that is not a choice" do
    single = add_field(@table, "Status", "single_select", { choices: %w[Open Done] })
    multi = add_field(@table, "Tags", "multi_select", { choices: [ "Roof", "Fence, wood", "Gate" ] })
    open, done = single.value_type.choices.map { it["id"] }
    roof, fence, gate = multi.value_type.choices.map { it["id"] }

    row = @write.create(@table, single.key => "done", multi.key => [ gate, "roof" ]).row
    assert_equal done, row.values[single.key]
    assert_equal [ roof, gate ], row.values[multi.key], "kept in the order of the choices"
    assert_equal [ fence ], @write.create(@table, multi.key => "Fence, wood").row.values[multi.key], "a choice with a comma"
    assert_equal [ roof, gate ], @write.create(@table, multi.key => "Gate, Roof").row.values[multi.key]
    assert_equal open, @write.create(@table, single.key => open).row.values[single.key]

    assert_equal [ "Status has no choice called Maybe." ], @write.create(@table, single.key => "Maybe").problems
    assert_equal [ "Tags has no choice called Shed." ], @write.create(@table, multi.key => [ roof, "Shed" ]).problems
    assert_equal [ "Status takes one choice." ], @write.create(@table, single.key => [ open, done ]).problems
  end

  test "a choice id cannot be mistaken for a name, nor a name for an id" do
    single = add_field(@table, "Code", "single_select", { choices: %w[c2 c1 c3] })
    named_c1 = single.value_type.choices.find { it["name"] == "c1" }["id"]
    assert single.value_type.choices.all? { it["id"].match?(Field::Types::Choices::ID_FORMAT) }

    assert_equal named_c1, @write.create(@table, single.key => "c1").row.values[single.key], "a plain write of c1 stores the choice named c1"
    assert_equal named_c1, @write.create(@table, single.key => named_c1).row.values[single.key], "and an id names its own choice"
    result = Fields::Shape.new(@owner, @table).add(name: "Odd", type: "single_select", options: { choices: [ "opt_abcdefghij" ] })
    assert_equal [ "A choice cannot be named like a choice id (opt_abcdefghij)." ], result.problems
  end

  test "a person is a member id, named by id, email or name" do
    person = add_field(@table, "Lead", "person")
    editor = members(:editor)

    assert_equal editor.id, @write.create(@table, person.key => editor.id).row.values[person.key]
    assert_equal editor.id, @write.create(@table, person.key => "EDDIE@example.com").row.values[person.key]
    row = @write.create(@table, person.key => "eddie editor").row
    assert_equal "Eddie Editor", person.value_type.format(person.value_type.read(row))
  end

  test "a new person value must be an active member; one stored before a deactivation stays, marked" do
    person = add_field(@table, "Lead", "person")
    member = members(:editor)
    row = @write.create(@table, person.key => member.id).row
    member.update_columns(deactivated_at: Time.current)
    person = Field.find(person.id)

    assert_equal [ "Lead must be an active member: Eddie Editor is deactivated." ], @write.create(@table, person.key => member.id).problems
    assert_equal [ "Lead must be an active member: Fran Former is deactivated." ], @write.create(@table, person.key => "fran@example.com").problems
    assert @write.update(row, { person.key => member.id }).ok?, "the value it already has stays"
    assert_equal member.id, Page.find(row.id).values[person.key]
    assert_equal "Eddie Editor (deactivated)", person.value_type.format(member.id)
  end

  test "an attachment holds files on the row, and refuses a file that belongs to something else" do
    files = add_field(@table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")

    row = @write.create(@table, files.key => [ upload ]).row
    assert_equal [ "plan.txt" ], row.files.map { it.filename.to_s }
    signed = row.values[files.key].sole
    assert_equal "plan.txt", files.value_type.format(row.values[files.key])

    other = @write.create(@table, {}).row
    assert_equal [ "Photos has a file that could not be found." ], @write.update(other, { files.key => [ signed ] }).problems

    @write.update(row, { files.key => [] })
    assert_empty row.reload.files.attachments
  end

  test "an attachment changed with add and remove keeps the row's other files" do
    files = add_field(@table, "Photos", "attachment")
    file = ->(name) { Rack::Test::UploadedFile.new(StringIO.new(name), "text/plain", original_filename: name) }
    row = @write.create(@table, files.key => { "add" => [ file.("oak"), file.("ash") ] }).row
    names = -> { files.value_type.blobs(row.reload.values[files.key]).map { it.filename.to_s } }
    assert_equal %w[ oak ash ], names.()
    oak, ash = row.values[files.key]

    assert @write.update(row, { files.key => { "add" => [ file.("yew") ], "remove" => [ oak ] } }).ok?
    assert_equal %w[ ash yew ], names.()
    assert_equal %w[ ash yew ], row.files.map { it.filename.to_s }.sort

    assert_empty @write.update(row, { files.key => { "remove" => [ oak, "made up" ] } }).changed, "what is gone already stays gone"
    assert_empty @write.update(row, { files.key => { "add" => [ ash ] } }).changed, "a file it holds is not added twice"

    other = @write.create(@table, {}).row
    assert_equal [ "Photos has a file that could not be found." ], @write.update(other, { files.key => { "add" => [ ash ] } }).problems
    assert_equal [ "Photos changes with add and remove, lists of files." ], @write.update(row, { files.key => { "add" => [], "keep" => [ ash ] } }).problems

    assert_no_difference -> { ActiveStorage::Blob.count } do
      over = @write.update(row, { files.key => { "add" => Array.new(19) { file.("more") } } })
      assert_equal [ "Photos can hold at most 20 files." ], over.problems
    end
    assert @write.update(row, { files.key => { "add" => [ ash, *Array.new(18) { file.("more") } ] } }).ok?, "what it holds counts once"
    assert_equal 20, names.().size

    assert @write.update(row, { files.key => { "remove" => row.values[files.key] } }).ok?
    assert_nil row.reload.values[files.key]
  end

  test "files are added and removed beside something in the list that is no file, which stays, and undone (#281)" do
    files = add_field(@table, "Photos", "attachment")
    names = add_field(@table, "Names", "formula", { "formula" => "{Photos}" })
    file = ->(name) { Rack::Test::UploadedFile.new(StringIO.new(name), "text/plain", original_filename: name) }
    row = @write.create(@table, files.key => [ file.("oak"), file.("ash") ]).row
    oak, ash = row.values[files.key]
    before = [ 5, oak, nil, { "a" => 1 }, ash ]
    row.update_columns(vals: row.values.merge(files.key => before).to_json)
    row.reload

    edits = nil
    assert @write.update(row, { files.key => { "add" => [ file.("yew") ], "remove" => [ oak ] } }) { edits = it }.ok?
    after = row.reload.values[files.key]
    assert_equal [ 5, nil, { "a" => 1 }, ash ], after.first(4)
    assert_equal "ash, yew", files.value_type.format(after)
    assert_equal %w[ ash yew ], row.files.map { it.filename.to_s }.sort
    assert_equal "ash, yew", names.value_type.format(row.values[names.key])

    undone = Rows::Batch.new(@owner, @table).call(rows: [ { "id" => row.id, "values" => { files.key => edits[files.key].first }, "expected" => { files.key => edits[files.key].last } } ])
    assert_empty undone.problems
    assert_equal before, row.reload.values[files.key]

    assert_equal [ "Photos has a file that could not be found." ], @write.update(row, { files.key => [ 6, ash ] }).problems, "nothing of the kind is added"
  end

  test "autonumber, created time and updated time are set by datum and refused when submitted" do
    number = add_field(@table, "No", "autonumber")
    created = add_field(@table, "Added", "created_time")
    updated = add_field(@table, "Changed", "updated_time")

    first = @write.create(@table, {}).row
    second = @write.create(@table, {}).row
    assert_equal [ 1, 2 ], [ first, second ].map { it.values[number.key] }
    assert_equal first.created_at.utc.iso8601, created.value_type.json(created.value_type.read(first))
    assert_equal first.updated_at, updated.value_type.read(first)

    result = @write.update(first, { number.key => 9, created.key => "2020-01-01", updated.key => "2020-01-01" })
    assert_equal [ "No is set by datum and cannot be changed.", "Added is set by datum and cannot be changed.",
                   "Changed is set by datum and cannot be changed." ], result.problems
  end

  test "a type's options are checked when the field is added" do
    result = Fields::Shape.new(@owner, @table).add(name: "Qty", type: "number", options: { decimals: "eleven" })
    assert_equal [ "Decimal places must be a whole number from 0 to 10." ], result.problems
    result = Fields::Shape.new(@owner, @table).add(name: "Status", type: "single_select", options: { choices: %w[Open open] })
    assert_equal [ "There are two choices called Open." ], result.problems
    result = Fields::Shape.new(@owner, @table).add(name: "Cost", type: "currency", options: { symbol: "." })
    assert_equal [ "A currency symbol cannot hold digits, a point, a comma, +, - or e." ], result.problems
    result = Fields::Shape.new(@owner, @table).add(name: "Odd", type: "spreadsheet")
    assert_equal [ "Type is not a field type." ], result.problems
  end
end
