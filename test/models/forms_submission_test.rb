require "test_helper"

# Sending a form: a row through the one write path, the form's own checks
# first, and a public form acting as itself.
class FormsSubmissionTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @lead = add_field(@jobs.table, "Lead", "person")
    @edit = Views::Edit.new(members(:owner), @jobs.table)
    @form = @edit.create("layout" => "form", "name" => "Job requests").view
    @edit.update(@form, "form" => { "field" => { "key" => @jobs.name.key, "label" => "What needs doing", "required" => "true" } })
    @form.reload
  end

  test "a member's form adds a row through the write path, logged as theirs" do
    result = Forms::Submission.new(@form, member: members(:editor)).call(
      @jobs.name.key => "Porch", @jobs.price.key => "1,250.5", @jobs.status.key => "done")

    assert result.ok?, result.problems.inspect
    row = result.row
    assert_equal({ @jobs.name.key => "Porch", @jobs.price.key => 1250.5, @jobs.status.key => @jobs.done }, row.values)
    assert_equal [ members(:editor) ], row.change_log.map(&:member).uniq
    assert_equal members(:editor), row.created_by
  end

  test "each problem comes back as a sentence by field, and nothing is written" do
    result = Forms::Submission.new(@form, member: members(:editor)).call(@jobs.name.key => " ", @jobs.price.key => "lots")

    refute result.ok?
    assert_equal({ @jobs.name.key => "What needs doing is needed." }, result.problems, "the form's checks come first")
    result = Forms::Submission.new(@form, member: members(:editor)).call(@jobs.name.key => "Porch", @jobs.price.key => "lots")
    assert_equal({ @jobs.price.key => "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." }, result.problems)
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "only the fields on the form are taken" do
    @edit.update(@form, "form" => { "field" => { "key" => @jobs.status.key, "shown" => "false" } })
    result = Forms::Submission.new(@form.reload, member: members(:editor)).call(@jobs.name.key => "Porch", @jobs.status.key => "Done", "f999" => "x")
    assert_equal({ @jobs.name.key => "Porch" }, result.row.values)
  end

  test "a member who may not edit the table cannot send it" do
    assert_raises(Access::Denied) { Forms::Submission.new(@form, member: members(:viewer)).call(@jobs.name.key => "Porch") }
  end

  test "a public form adds a row as the form, never a member, and only while its link is on" do
    @edit.switch_on_form_link(@form)
    result = Forms::Submission.new(@form.reload, member: nil).call(@jobs.name.key => "Gutter", @lead.key => members(:owner).id)

    assert result.ok?
    row = result.row
    assert_equal({ @jobs.name.key => "Gutter" }, row.values, "a person field is not on a public form")
    assert_nil row.created_by
    change = row.change_log.sole
    assert_equal [ nil, @form.id ], [ change.member_id, change.form_id ]
    assert_equal "Public form: Job requests", Activity::Sentences.actor_name(change)
    assert_equal "Public form: Job requests set Name to Gutter", Activity::Sentences.new(row, [ change ]).for(change)

    @form.destroy!
    assert_equal "Public form: a deleted form", Activity::Sentences.actor_name(change.reload)
  end

  test "a public form only adds rows: it cannot change, clear or remove anything" do
    @edit.switch_on_form_link(@form)
    write = Rows::Write.new(nil, form: @form.reload)
    assert_raises(Access::Denied) { write.update(@jobs.roof, { @jobs.name.key => "Mine" }) }
    assert_raises(Access::Denied) { write.trash(@jobs.roof) }
    assert_raises(Access::Denied) { write.clear(@jobs.table, [ @jobs.roof.id ], [ @jobs.price.key ]) }
    assert_raises(Access::Denied) { write.create(Page.add_table(created_by: members(:owner), title: "Other"), {}) }
    assert_equal "Roof", @jobs.roof.reload.title
  end

  test "a public form is off when its link is off, its table is trashed, or the table or a page above it is restricted" do
    write = -> { Forms::Submission.new(@form.reload, member: nil).call(@jobs.name.key => "Gutter") }
    assert_raises(Access::Denied, "no link yet") { write.call }

    @edit.switch_on_form_link(@form)
    assert write.call.ok?
    stale = View.find(@form.id)
    @edit.switch_off_form_link(@form)
    assert_raises(Access::Denied, "read inside the transaction") { Rows::Write.new(nil, form: stale).create(@jobs.table, {}) }

    @edit.switch_on_form_link(@form)
    Sharing.new(members(:owner), @jobs.table).restrict
    assert_raises(Access::Denied) { write.call }
    Sharing.new(members(:owner), @jobs.table).open
    assert write.call.ok?

    folder = Page.add(created_by: members(:owner), title: "Office")
    @jobs.table.move_to(parent: folder, sharing_confirmed: true, by: members(:owner))
    Sharing.new(members(:owner), folder).restrict
    assert_raises(Access::Denied, "a restricted page above") { write.call }
    Sharing.new(members(:owner), folder).open

    @jobs.table.reload.trash
    assert_raises(Access::Denied) { write.call }
  end

  test "a public form's honeypot: filled in, nothing is written and it looks sent" do
    @edit.switch_on_form_link(@form)
    result = Forms::Submission.new(@form.reload, member: nil).call({ @jobs.name.key => "Spam" }, "http://spam.example")
    assert result.ok?
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "a submission over the size limit is refused" do
    long = add_field(@jobs.table, "Notes", "long_text")
    @edit.update(@form, "form" => { "field" => { "key" => long.key, "shown" => "true" } })
    @edit.switch_on_form_link(@form)
    notes = ("word " * 2_000).strip
    values = { @jobs.name.key => "x" }.merge(long.key => notes)
    40.times { |i| values["junk#{i}"] = notes } # not on the form: ignored, never counted
    assert Forms::Submission.new(@form.reload, member: nil).call(values).ok?

    stub_const(Forms::Submission, :MAXIMUM_TEXT_BYTES, 5_000) do
      result = Forms::Submission.new(@form, member: nil).call(@jobs.name.key => "x", long.key => notes)
      assert_equal [ "This form is too long to send. Shorten what you wrote." ], result.base
    end
  end

  test "files on a public form: off unless allowed; then limited in count, size and type" do
    photos = add_field(@jobs.table, "Photos", "attachment")
    @edit.update(@form, "form" => { "field" => { "key" => photos.key, "shown" => "true" } })
    @edit.switch_on_form_link(@form)
    png = -> { upload(Rails.root.join("public/icon.png").binread, "photo.png", "image/png") }

    row = Forms::Submission.new(@form.reload, member: nil).call(@jobs.name.key => "a", photos.key => [ "", png.call ]).row
    assert_equal({ @jobs.name.key => "a" }, row.values, "off by default: the file is ignored")

    @edit.update(@form, "form" => { "public_files" => "true" })
    send = ->(files) { Forms::Submission.new(@form.reload, member: nil).call(@jobs.name.key => "b", photos.key => [ "" ] + files) }
    assert_equal({ photos.key => "Photos takes at most 3 files." }, send.call(Array.new(4) { png.call }).problems)
    assert_equal({ photos.key => "page.html is not a file this form takes: send an image, a PDF or a text file." },
      send.call([ upload("<html><body>hi</body></html>", "page.html", "image/png") ]).problems, "the type is read from the file, not the browser")
    assert_equal({ photos.key => "fake.png is not a file this form takes: send an image, a PDF or a text file." },
      send.call([ upload("MZ\x90\x00 not a picture", "fake.png", "image/png") ]).problems)
    stub_const(Forms::Submission, :MAXIMUM_FILE_BYTES, 100) do
      assert_equal({ photos.key => "photo.png is larger than 100 Bytes." }, send.call([ png.call ]).problems)
    end
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("someone's file"), filename: "theirs.txt")
    result = send.call([ blob.signed_id, png.call ])
    assert result.ok?
    assert_equal [ "photo.png" ], result.row.files.map { it.filename.to_s }, "a public form never takes a stored file"
  end

  private
    def upload(content, name, type)
      Rack::Test::UploadedFile.new(StringIO.new(content.b), type, true, original_filename: name)
    end

    def stub_const(owner, name, value)
      old = owner.const_get(name)
      owner.send(:remove_const, name)
      owner.const_set(name, value)
      yield
    ensure
      owner.send(:remove_const, name)
      owner.const_set(name, old)
    end
end
