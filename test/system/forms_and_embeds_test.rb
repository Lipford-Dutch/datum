require "application_system_test_case"

# What only shows in a browser: a view put in a page body through the
# picker and shown live, a form sent inside a page, and a public form sent
# signed out in a fresh browser.
class FormsAndEmbedsTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Job requests").view
  end

  test "an editor puts a grid in a page body with the picker; shown, it is live, and a form beside it sends in place" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    find(".page-form lexxy-editor [contenteditable]").click
    find(".page-form lexxy-editor [contenteditable]").send_keys("Our jobs")
    assert_selector ".save-status", text: "Saved"

    click_on "Insert a view"
    within("dialog[open]") do
      click_on "Jobs"
      click_on "All rows"
    end
    assert_no_selector "dialog[open]"
    assert_selector ".page-form lexxy-editor .embed-card", text: "Embedded view: Jobs · All rows"
    wait_for { Page.find(pages(:handbook).id).body.body.to_html.include?(@jobs.table.views.first.attachable_sgid) }

    body = Page.find(pages(:handbook).id)
    body.update_body(body.body.body.to_html + embed(@form), version: body.body_version, session: members(:editor).sessions.last)
    visit page_path(pages(:handbook))
    within(".embed--grid") do
      assert_selector "[data-live=connected]"
      assert_selector "[role=gridcell]", text: "Roof"
    end
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.name.key => "Roof and gutters" })
    within(".embed--grid") { assert_selector "[role=gridcell]", text: "Roof and gutters" }

    within(".embed--form") do
      fill_in "Price", with: "lots"
      click_on "Send"
      assert_selector ".form-card__problem", text: "Price is not a number"
      fill_in "Name", with: "Porch"
      fill_in "Price", with: "300"
      click_on "Send"
      assert_selector ".form-card__sent", text: "Thank you"
    end
    assert_equal page_path(pages(:handbook)), current_path, "the form sent in place"
    within(".embed--grid") { assert_selector "[role=gridcell]", text: "Porch" }

    # Rows someone else adds below the small frame are counted and said.
    name = @jobs.name.key
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 15.times.map { { name => "Extra #{it + 1}" } })
    within(".embed--grid") do
      assert_selector ".grid-footer__count", text: "18 rows"
      assert_selector ".grid-footer__status", text: /\d+ new rows/
      click_on "Show"
      assert_selector "[role=gridcell]", text: "Extra 15"
    end
  end

  test "a public form works signed out in a fresh browser and shows no member names" do
    token = Views::Edit.new(members(:owner), @jobs.table).switch_on_form_link(@form)
    lead = add_field(@jobs.table, "Lead", "person")

    using_session(:visitor) do
      visit public_form_path(token: token)
      assert_selector "h2", text: "Job requests"
      assert_no_field lead.name
      [ "Olive Owner", "Eddie Editor", "Vera Viewer" ].each { assert_no_text it }

      fill_in "Name", with: "Leaking roof"
      fill_in "Price", with: "lots"
      click_on "Send"
      assert_selector ".form-card__problem", text: "Price is not a number"
      assert_field "Name", with: "Leaking roof"
      fill_in "Price", with: "120"
      select "Open", from: "Status"
      click_on "Send"
      assert_selector ".form-card__sent", text: "Thank you"
    end

    row = @jobs.table.live_rows.find_by!(title: "Leaking roof")
    assert_equal [ nil, @form.id ], [ row.change_log.first.member_id, row.change_log.first.form_id ]
  end

  private
    def embed(view)
      %(<action-text-attachment sgid="#{view.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>)
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end
