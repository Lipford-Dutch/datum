require "test_helper"

# The change log reads as sentences, each value formatted by its field's type
# as the field was then: a select choice renamed since, a field deleted since
# and a deactivated member all still read correctly.
class ActivitySentencesTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @write = Rows::Write.new(members(:editor))
  end

  test "a select change reads by the choices' names, and their names now once renamed" do
    @write.update(@jobs.roof, { @jobs.status.key => "Done" })
    assert_equal "Eddie Editor changed Status from Open to Done", latest(@jobs.roof)

    Fields::Shape.new(members(:owner), @jobs.table).update_choices(@jobs.status,
      [ { "id" => @jobs.open, "name" => "Quoted" }, { "id" => @jobs.done, "name" => "Scheduled" } ])
    assert_equal "Eddie Editor changed Status from Open (now Quoted) to Done (now Scheduled)", latest(@jobs.roof)
  end

  test "every field type reads as a member would read it" do
    fields = {
      text: add_field(@jobs.table, "Note", "text"),
      long: add_field(@jobs.table, "Details", "long_text"),
      number: add_field(@jobs.table, "Qty", "number"),
      percent: add_field(@jobs.table, "Margin", "percent"),
      check: add_field(@jobs.table, "Paid", "checkbox"),
      date: add_field(@jobs.table, "Start", "date"),
      time: add_field(@jobs.table, "Visit", "date", { include_time: true }),
      tags: add_field(@jobs.table, "Tags", "multi_select", { choices: %w[Roofing Urgent] }),
      person: add_field(@jobs.table, "Lead", "person"),
      url: add_field(@jobs.table, "Site", "url"),
      email: add_field(@jobs.table, "Contact", "email"),
      phone: add_field(@jobs.table, "Phone", "phone"),
      files: add_field(@jobs.table, "Photos", "attachment")
    }
    row = @jobs.roof
    long_before = "First line of a long description that goes on and on about the roof and its gutters"
    upload = Rack::Test::UploadedFile.new(StringIO.new("x"), "image/png", original_filename: "roof.png")
    @write.update(row, { fields[:long].key => long_before, fields[:check].key => true })

    expected = {
      [ :text, "Bring a ladder" ] => "Eddie Editor set Note to Bring a ladder",
      [ :long, "Short now" ] => "Eddie Editor changed Details from First line of a long description that goes on and on... to Short now",
      [ :number, "1234.5" ] => "Eddie Editor set Qty to 1,234.5",
      [ :percent, "12.5" ] => "Eddie Editor set Margin to 12.5%",
      [ :check, false ] => "Eddie Editor unticked Paid",
      [ :date, "2026-11-29" ] => "Eddie Editor set Start to November 29, 2026",
      [ :time, "2026-11-29 14:02" ] => "Eddie Editor set Visit to November 29, 2026 14:02 UTC",
      [ :tags, "Roofing, Urgent" ] => "Eddie Editor set Tags to Roofing, Urgent",
      [ :person, members(:viewer).id ] => "Eddie Editor set Lead to Vera Viewer",
      [ :url, "example.com" ] => "Eddie Editor set Site to https://example.com",
      [ :email, "sam@example.com" ] => "Eddie Editor set Contact to sam@example.com",
      [ :phone, "555 0100" ] => "Eddie Editor set Phone to 555 0100",
      [ :files, [ upload ] ] => "Eddie Editor set Photos to roof.png",
      [ :price, "" ] => "Eddie Editor cleared Price (it was $1,200.00)"
    }
    expected.each do |(name, value), sentence|
      field = fields[name] || @jobs.price
      result = @write.update(row, { field.key => value })
      assert result.ok?, result.problems.to_sentence
      assert_equal sentence, latest(row), name.to_s
    end
    assert_includes sentences(row), "Eddie Editor ticked Paid"
  end

  test "a member value and a change's author read by name after they are deactivated" do
    lead = add_field(@jobs.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(@jobs.fence, { lead.key => members(:editor).id })
    Rows::Write.new(members(:editor)).update(@jobs.roof, { @jobs.price.key => "99" })
    members(:editor).deactivate

    assert_equal "Olive Owner set Lead to Eddie Editor (deactivated)", latest(@jobs.fence)
    assert_equal "Eddie Editor changed Price from $1,200.00 to $99.00", latest(@jobs.roof)
  end

  test "a change to a field deleted since reads by the field's last name" do
    crew = add_field(@jobs.table, "Crew", "text")
    @write.update(@jobs.roof, { crew.key => "North" })
    Fields::Shape.new(members(:owner), @jobs.table).rename(crew, "Team")
    Fields::Shape.new(members(:owner), @jobs.table).delete(crew.reload)

    assert_equal "Olive Owner cleared Team (it was North)", latest(@jobs.roof)
    assert_includes sentences(@jobs.roof), "Eddie Editor set Team to North"
  end

  test "a retype reads the old value with the old type and the new with the new" do
    stage = add_field(@jobs.table, "Stage", "text")
    @write.update(@jobs.roof, { stage.key => "Quoted" })
    Fields::Shape.new(members(:owner), @jobs.table).retype(stage, type: "single_select")
    assert_equal "Olive Owner changed Stage from Quoted to Quoted", latest(@jobs.roof)
  end

  test "the table's own log: a field added, renamed, retyped, its choices changed, moved and deleted" do
    shape = Fields::Shape.new(members(:owner), @jobs.table)
    crew = shape.add(name: "Crew", type: "text").field
    shape.rename(crew, "Team")
    shape.retype(crew.reload, type: "number")
    shape.update_choices(@jobs.status, %w[Open Done Paid])
    shape.move(crew.reload, before: @jobs.price)
    shape.delete(crew.reload)

    assert_equal [
      "Olive Owner deleted the field Team",
      "Olive Owner moved the field Team",
      "Olive Owner changed the choices of Status",
      "Olive Owner changed the type of Team from Text to Number",
      "Olive Owner renamed the field Crew to Team",
      "Olive Owner added the field Crew (Text)"
    ], sentences(@jobs.table).first(6)
  end

  test "a change with no member reads as Someone" do
    change = Change.new(page: @jobs.roof, field_key: @jobs.price.key, old_value: nil, new_value: 5, created_at: Time.current)
    assert_equal "Someone set Price to $5.00", Activity::Sentences.new(@jobs.roof, [ change ]).for(change)
    table_change = Change.new(page: @jobs.table, field_key: "f1", old_value: nil, new_value: { "name" => "Crew", "type" => "text" }, created_at: Time.current)
    assert_equal "Someone added the field Crew (Text)", Activity::Sentences.new(@jobs.table, [ table_change ]).for(table_change)
  end

  private
    def sentences(page)
      activity = Activity.new(page)
      activity.entries.reject(&:comment?).map { activity.sentences.for(it.record) }
    end

    def latest(page) = sentences(page).first
end
