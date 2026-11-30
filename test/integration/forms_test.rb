require "test_helper"

# The form layout for members: added from the view tabs, sent by any member
# who may edit the table, the row logged as theirs; refused, the problems are
# beside the fields with what was typed.
class FormsTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @lead = add_field(@jobs.table, "Lead", "person")
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Job requests").view
  end

  test "an editor adds a form from the view tabs" do
    sign_in_as members(:editor)
    get page_path(@jobs.table)
    assert_select "form[action='#{page_views_path(@jobs.table)}'] button", "Add a form"

    post page_views_path(@jobs.table), params: { layout: "form" }
    view = @jobs.table.views.reload.last
    assert_redirected_to page_view_path(@jobs.table, view)
    assert_equal [ "Form 3", "form" ], [ view.name, view.layout ]
  end

  test "an editor fills the form in and the row is theirs" do
    sign_in_as members(:editor)
    get page_view_path(@jobs.table, @form)
    assert_response :success
    assert_select "turbo-frame#form_#{@form.id} h2", "Job requests"
    assert_select "label", "Price"
    assert_select "select[name='values[#{@lead.key}]'] option", text: "Vera Viewer"

    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Porch", @jobs.price.key => "300", @lead.key => members(:viewer).id } }
    assert_redirected_to page_view_path(@jobs.table, @form, sent: 1)
    follow_redirect!
    assert_select ".form-card__sent", /Thank you/
    row = @jobs.table.live_rows.find_by!(title: "Porch")
    assert_equal [ members(:editor) ], row.change_log.map(&:member).uniq

    get page_activity_path(row)
    assert_match "Eddie Editor set Price to $300.00", response.body
  end

  test "a refused value comes back as a sentence beside its field, with what was typed" do
    Views::Edit.new(members(:owner), @jobs.table).update(@form, "form" => { "field" => { "key" => @jobs.status.key, "required" => "true", "help" => "Open or Done" } })
    sign_in_as members(:editor)
    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Porch", @jobs.price.key => "lots", @jobs.status.key => "" } }

    assert_response :unprocessable_entity
    assert_select "#form_#{@form.id}_problem_#{@jobs.status.key}", "Status is needed."
    assert_select "#form_#{@form.id}_help_#{@jobs.status.key}", "Open or Done"
    assert_select "select[aria-describedby='form_#{@form.id}_help_#{@jobs.status.key} form_#{@form.id}_problem_#{@jobs.status.key}']"
    assert_select "input[name='values[#{@jobs.name.key}]'][value='Porch']", 1, "what was typed is kept"
    assert_select "input[name='values[#{@jobs.price.key}]'][value='lots']"
    assert_equal 2, @jobs.table.live_rows.count

    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Porch", @jobs.price.key => "lots", @jobs.status.key => "Open" } }
    assert_select "#form_#{@form.id}_problem_#{@jobs.price.key}", "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50."
  end

  test "next to the public link, the settings show exactly what a stranger sees" do
    sign_in_as members(:editor)
    get page_view_path(@jobs.table, @form)
    assert_select ".form-settings__preview" do
      assert_select "h2", "Job requests"
      assert_select "[name='values[#{@jobs.name.key}]']"
      assert_select "[name='values[#{@lead.key}]']", 0, "no person field on the public form"
      assert_select "fieldset[disabled]"
      assert_select "input[type=submit]", 0
    end
    assert_select "[id='form_#{@form.id}']", 1, "the preview has ids of its own"
  end

  test "form settings of the wrong shape answer 422 with a sentence" do
    sign_in_as members(:editor)
    patch page_view_path(@jobs.table, @form), params: { view: { form: { title: { a: "x" } } } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "The title must be text." ], response.parsed_body["errors"]
    assert_equal({}, @form.reload.form_settings)
  end

  test "a row page and its activity answer HTML only" do
    sign_in_as members(:editor)
    [ page_path(@jobs.roof), page_activity_path(@jobs.roof), page_path(@jobs.table), page_path(pages(:handbook)) ].each do |path|
      get path, headers: { "Accept" => "application/json" }
      assert_response :not_acceptable, path
    end
    get page_path(@jobs.roof), headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }
    assert_response :success, "Turbo following a redirect still gets the page"
  end

  test "a viewer sees the form but cannot send it" do
    sign_in_as members(:viewer)
    get page_view_path(@jobs.table, @form)
    assert_response :success
    assert_select "fieldset.form-card__fields[disabled]"
    assert_select "input[type=submit][value=Send]", 0
    assert_select "summary", text: "Form settings", count: 0
    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Porch" } }
    assert_response :not_found
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "a grid view is not a form" do
    sign_in_as members(:editor)
    post page_view_submission_path(@jobs.table, @jobs.table.views.first), params: { values: { @jobs.name.key => "Porch" } }
    assert_response :not_found
  end

  test "an editor changes the form's settings one part at a time" do
    sign_in_as members(:editor)
    patch page_view_path(@jobs.table, @form, settings: 1), params: { view: { form: { title: "Ask us", message: "We will call you." } } }
    assert_redirected_to page_view_path(@jobs.table, @form, settings: 1)
    patch page_view_path(@jobs.table, @form, settings: 1), params: { view: { form: { field: { key: @jobs.price.key, label: "Budget", required: "true" } } } }
    patch page_view_path(@jobs.table, @form, settings: 1), params: { view: { form: { move: { field: @jobs.price.key, direction: "up" } } } }
    follow_redirect!
    assert_select "details.form-settings[open]"
    assert_select ".form-card__title", "Ask us"
    assert_equal [ "Budget", "Name" ], @form.reload.form.entries.first(2).map(&:label)
    assert_select "label", "Budget (required)"
  end

  test "a forged post to the member form is refused: CSRF still holds" do
    sign_in_as members(:editor)
    ActionController::Base.allow_forgery_protection = true
    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Porch" } }
    assert_response :unprocessable_entity
    assert_equal 2, @jobs.table.live_rows.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
