require "test_helper"

# A browser puts a form's old values back after Back or a reload, unless the
# form says autocomplete="off". typed_early.js takes a value the server did not
# send as typed just now, so every form that asks it must say so.
class FieldsPutBackTest < ActionDispatch::IntegrationTest
  ASKING = %w[autosave row-form setting].map { "form[data-controller~=#{it}]" }.join(", ")

  # All but the buttons and the hidden fields that no script changes.
  FIELDS = "input:not([type=submit]):not([type=button]):not([type=hidden]), select, textarea, input[name=expected], input[name='page[body_version]']".freeze
  KINDS = { "a row's fields and notes" => %w[text textarea checkbox date datetime-local select url email tel file hidden], "an import's preview" => %w[text select checkbox],
            "an import's preview, into a table" => %w[select checkbox] }.freeze

  setup do
    @jobs = create_jobs_table
    sign_in_as members(:owner)
  end

  {
    "a page's title and body" => [ %w[autosave autosave], -> { page_path(pages(:handbook)) } ],
    "a row's fields and notes" => [ %w[row-form autosave], -> { page_path(row_of_every_type) } ],
    "the workspace's settings" => [ %w[setting setting], -> { workspace_path } ],
    "an import's preview" => [ %w[autosave], -> { import_path(upload_import("Name,Day\nRoof,03/04/2026\n")) } ],
    "an import's preview, into a table" => [ %w[autosave], -> { import_path(into_a_table) } ]
  }.each do |what, (controllers, path)|
    test "#{what}: the form and each field tell the browser to put nothing back" do
      get instance_exec(&path)
      forms = css_select(ASKING)
      assert_equal controllers, forms.map { it["data-controller"] }
      assert_equal [ "off" ], forms.map { it["autocomplete"] }.uniq
      silent = forms.flat_map { it.css(FIELDS).to_a }.reject { it["autocomplete"] == "off" }
      assert_empty silent.map(&:to_s)
      assert_empty KINDS.fetch(what, []) - forms.flat_map { it.css(FIELDS).map { |field| field["type"] || field.name } }, "the page has a field of each kind"
    end
  end

  # form_with passes on a few options by name and drops the others without a word.
  test "no form_with is given autocomplete where it is dropped" do
    calls = Rails.root.glob("app/views/**/*.erb").flat_map { |file| file.read.scan(/form_with\b.*?%>/m) }
    assert_operator calls.size, :>, 30
    assert_empty calls.select { it.gsub(/html: \{.*?\}/m, "").include?("autocomplete:") }
  end

  private
    def row_of_every_type
      choices = { "choices" => [ { "name" => "Red" } ] }
      { "long_text" => {}, "currency" => {}, "percent" => {}, "checkbox" => {}, "date" => {}, "multi_select" => choices, "person" => {}, "url" => {}, "email" => {}, "phone" => {}, "attachment" => {} }
        .each { |type, options| add_field(@jobs.table, type.humanize, type, options) }
      add_field(@jobs.table, "At", "date", { "include_time" => true })
      other = add_field(@jobs.table, "Next to", "link", { "table" => @jobs.table.id })
      files = @jobs.table.reload.fields.find { it.type == "attachment" }
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "plan.txt")
      Rows::Write.new(members(:owner)).update(@jobs.roof, { other.key => [ @jobs.fence.id ], files.key => [ blob.signed_id ] }).then { assert_empty it.problems }
      @jobs.roof
    end

    def into_a_table = upload_import("Name,Status\nGate,Waiting\n", table: @jobs.table)
end
