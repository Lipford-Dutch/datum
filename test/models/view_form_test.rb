require "test_helper"

# A form's settings: which fields it shows and how, changed one part at a time.
class ViewFormTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @lead = add_field(@jobs.table, "Lead", "person")
    @number = add_field(@jobs.table, "Number", "autonumber")
    @edit = Views::Edit.new(members(:editor), @jobs.table)
    @form = @edit.create("layout" => "form").view
  end

  test "a new form shows every field a member fills in, in table order, and no field set by datum" do
    assert_equal [ "Form 2", "form" ], [ @form.name, @form.layout ]
    assert_equal %w[Name Price Status Lead], @form.form.entries.map(&:label)
    assert_equal %w[Name Price Status], @form.form.entries(public: true).map(&:label), "a person field would list the members"
    assert_equal "Form 2", @form.form.title, "the view's name, never the table's"
    assert_equal View::Form::DEFAULT_MESSAGE, @form.form.message
  end

  test "each field's label, help, required and place change on their own, so two members both keep theirs" do
    other = Views::Edit.new(members(:owner), @jobs.table)
    assert @edit.update(@form, "form" => { "field" => { "key" => @jobs.price.key, "label" => "Budget", "required" => "true" } }).ok?
    assert other.update(@form, "form" => { "field" => { "key" => @jobs.status.key, "help" => "Leave it Open" } }).ok?
    assert @edit.update(@form, "form" => { "move" => { "field" => @jobs.status.key, "direction" => "up" } }).ok?
    assert other.update(@form, "form" => { "field" => { "key" => @lead.key, "shown" => "false" } }).ok?
    assert @edit.update(@form, "form" => { "title" => "Ask for a job", "intro" => "We reply in a day." }).ok?

    entries = @form.reload.form.entries
    assert_equal "Leave it Open", entries[1].help
    assert_equal [ "Name", "Status", "Budget" ], entries.map(&:label)
    assert_equal [ false, false, true ], entries.map(&:required)
    assert_equal [ "Ask for a job", "We reply in a day." ], [ @form.form.title, @form.form.intro ]
    assert_equal [ @lead ], @form.form.unlisted

    assert @edit.update(@form, "form" => { "field" => { "key" => @lead.key, "shown" => "true" } }).ok?
    assert_equal "Lead", @form.reload.form.entries.last.label, "put back, it goes last"
  end

  test "a field set by datum, or one the table does not have, cannot be put on a form" do
    @edit.update(@form, "form" => { "field" => { "key" => @number.key, "shown" => "true" } })
    @edit.update(@form, "form" => { "field" => { "key" => "f999", "shown" => "true" } })
    assert_not_includes @form.reload.form.entries.map(&:key), @number.key
    assert_equal 4, @form.form.entries.size
  end

  test "files are on a public form only when its settings allow them" do
    photos = add_field(@jobs.table, "Photos", "attachment")
    @edit.update(@form, "form" => { "field" => { "key" => photos.key, "shown" => "true" } })
    assert_not_includes @form.reload.form.entries(public: true).map(&:key), photos.key
    @edit.update(@form, "form" => { "public_files" => "true" })
    assert_includes @form.reload.form.entries(public: true).map(&:key), photos.key
  end

  test "settings that are too long are refused with a sentence" do
    result = @edit.update(@form, "form" => { "title" => "x" * 201, "field" => { "key" => @jobs.price.key, "help" => "y" * 2_001 } })
    assert_equal [ "The title is longer than 200 characters.", "A help text is longer than 2000 characters." ], result.problems
    assert_equal "Form 2", @form.reload.form.title
  end

  test "settings of the wrong shape are refused whole with a sentence, and nothing is stored" do
    {
      { "title" => { "a" => "x" } } => "The title must be text.",
      { "intro" => [ "x" ] } => "The introduction must be text.",
      { "public_files" => "yes" } => "Whether the public form takes files must be true or false.",
      { "field" => "f1" } => "A field's settings must be names and values.",
      { "field" => { "key" => [ "f1" ] } } => "A field's settings must name the field.",
      { "field" => { "key" => @jobs.price.key, "required" => "sometimes" } } => "Whether a field is required must be true or false.",
      { "field" => { "key" => @jobs.price.key, "label" => { "x" => "y" } } } => "A label must be text.",
      { "move" => { "field" => @jobs.price.key, "direction" => "sideways" } } => "A move must name a field and go up or down."
    }.each do |change, sentence|
      result = @edit.update(@form, "form" => change.merge("message" => "Thanks"))
      assert_equal [ sentence ], result.problems, change.inspect
    end
    assert_equal [ [ "Form 2", View::Form::DEFAULT_MESSAGE ], {} ], [ [ @form.reload.form.title, @form.form.message ], @form.form_settings ]
    assert_equal [ "The form's settings must be names and values." ], @edit.update(@form, "form" => "x").problems
    assert @edit.update(@form, "form" => { "public_files" => "1", "title" => "Fine" }).ok?, "a refusal is not kept for the next change"
  end

  test "a duplicate keeps the form's settings but not its public link" do
    @edit.update(@form, "form" => { "title" => "Requests" })
    @edit.switch_on_form_link(@form)
    copy = @edit.duplicate(@form.reload).view
    assert_equal [ "form", "Requests", false ], [ copy.layout, copy.form.title, copy.public_link? ]
  end

  test "the public link is shown once, kept only as a digest, and a new one stops the old" do
    token = @edit.switch_on_form_link(@form)
    assert_equal @form, View.find_form(token)
    assert_equal Share.digest(token), @form.reload.form_token_digest
    newer = @edit.switch_on_form_link(@form)
    assert_nil View.find_form(token)
    assert_equal @form, View.find_form(newer)
    @edit.switch_off_form_link(@form)
    assert_nil View.find_form(newer)
    assert_nil @edit.switch_on_form_link(@jobs.table.views.first), "a grid has no public link"
    assert_raises(Access::Denied) { Views::Edit.new(members(:viewer), @jobs.table).switch_on_form_link(@form) }
  end
end
