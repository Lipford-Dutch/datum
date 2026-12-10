require "test_helper"

# The small things of #73: reading and editing a page, safe links, undo after
# a delete, agents let back in, and labels.
class RoughEdgesTest < ActionDispatch::IntegrationTest
  test "a page with a body opens to read, one without opens to write, and Edit and Done turn it" do
    sign_in_as members(:editor)
    get page_path(pages(:handbook))
    assert_select "lexxy-editor.page-body"
    assert_select "a", "Done"

    pages(:handbook).update!(body: "<p>Read me</p>")
    get page_path(pages(:handbook))
    assert_select ".page-body", /Read me/
    assert_select "lexxy-editor.page-body", 0
    assert_equal [ "Edit" ], linked_to(page_path(pages(:handbook), edit: "body"), within: "turbo-frame#body_#{pages(:handbook).id}").map { it.text.strip }
    get page_path(pages(:handbook), edit: "body")
    assert_select "lexxy-editor.page-body[autofocus] lexxy-prompt[trigger='@'][src='#{page_mentions_path(pages(:handbook))}']"

    pages(:handbook).update!(body: "")
    get page_path(pages(:handbook), edit: "done")
    assert_select "lexxy-editor.page-body", 0
    assert_select "a", "Edit"
  end

  test "a viewer reads, with nothing to edit, whatever the address asks" do
    sign_in_as members(:viewer)
    get page_path(pages(:handbook), edit: "body")
    assert_select "lexxy-editor.page-body", 0
    assert_select "a", text: "Edit", count: 0
  end

  test "a file in a page body is named by a link to it" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("quote"), filename: "quote.txt", content_type: "text/plain")
    pages(:handbook).update!(body: ActionText::Content.new("<p>x</p>").append_attachables([ blob ]))
    sign_in_as members(:viewer)
    get page_path(pages(:handbook))
    assert_equal [ "quote.txt" ], linked_to(rails_blob_path(blob, disposition: "attachment"), within: ".page-body").map(&:text)
  end

  test "an address on a row opens, emails or calls, for whoever reads it; anything else stays text" do
    jobs = create_jobs_table
    site, mail, phone = %w[url email phone].map { add_field(jobs.table, "Its #{it}", it) }
    Rows::Write.new(members(:owner)).update(jobs.roof, { site.key => "https://example.com/a?b=1", mail.key => "sam@example.com", phone.key => "+1 (336) 555-0100" })
    links = [ "https://example.com/a?b=1", "mailto:sam@example.com", "tel:+13365550100" ]
    %i[viewer editor].each do |role|
      sign_in_as members(role)
      get page_path(jobs.roof)
      links.each { |href| assert_equal 1, linked_to(href).size, "#{role}: #{href}" }
    end

    # However it got there, nothing but a web page, an email or a call is a link.
    helper = ApplicationController.helpers
    [ "javascript:alert(1)", " JavaScript:alert(1)", "data:text/html,x", "vbscript:x", "file:///etc/passwd", "//example.com", "https://", "ht tp://x" ].each { assert_nil helper.value_address(site, it), it }
    [ "not an address", "a@b?bcc=c@d", "javascript:alert(1)" ].each { assert_nil helper.value_address(mail, it), it }
    assert_nil helper.value_address(phone, "none")
    assert_equal "tel:123%23,9", helper.value_address(phone, "javascript:123#,9"), "only what can be dialled"
  end

  test "a row deleted comes back by its restoration, as JSON; the trash says undo on a page" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    delete page_path(jobs.roof), as: :json
    assert_response :no_content
    assert jobs.roof.reload.trashed?
    post trash_page_restoration_path(jobs.roof), as: :json
    assert_response :no_content
    assert_not jobs.roof.reload.trashed?

    delete page_path(pages(:handbook))
    follow_redirect!
    assert_select ".flash form[action='#{trash_page_restoration_path(pages(:handbook))}'] button", "Undo"

    jobs.roof.reload.then { Rows::Write.new(members(:editor)).trash(it) }
    sign_in_as members(:viewer)
    post trash_page_restoration_path(jobs.roof), as: :json
    assert_includes [ 403, 404 ], response.status
    assert jobs.roof.reload.trashed?
  end

  test "a deactivated agent is let back in by its person, and not when they may no longer have agents" do
    agent, token = create_agent(members(:editor))
    sign_in_as members(:editor)
    post account_agent_deactivation_path(agent)
    get account_agents_path
    assert_select "form[action='#{account_agent_deactivation_path(agent)}'] button", "Reactivate"
    delete account_agent_deactivation_path(agent)
    assert agent.reload.active?

    agent.deactivate
    sign_in_as members(:viewer)
    delete account_agent_deactivation_path(agent)
    assert_response :not_found
    members(:editor).update_column(:role, "viewer")
    assert_not agent.reload.reactivate
    assert_not agent.reload.active?
  end

  test "deactivating a member asks first" do
    sign_in_as members(:owner)
    get members_path
    assert_select "form[data-turbo-confirm] button[aria-label^='Deactivate']"
  end

  test "Webhooks are in the account menu of those who may open them" do
    { owner: 1, editor: 1, viewer: 0 }.each do |role, count|
      sign_in_as members(role)
      get root_path
      assert_select ".header-menu a[href='#{webhooks_path}']", count, role.to_s
    end
  end

  test "an export is downloaded by a button beside its address" do
    sign_in_as members(:owner)
    post exports_path, params: { kind: "backup" }
    follow_redirect!
    link = css_select("input[aria-label='Link to copy']").first["value"]
    assert_equal [ "Download" ], linked_to(link).map(&:text)
    assert_equal "false", linked_to(link).first["data-turbo"]
  end

  test "URL is in capitals, a form's title starts as its view's name, and Docker passes the limits on" do
    assert_equal "URL", Field::Types::Url.label
    jobs = create_jobs_table
    form = Views::Edit.new(members(:owner), jobs.table).create("layout" => "form", "name" => "Job requests").view
    sign_in_as members(:editor)
    get page_view_path(jobs.table, form)
    assert_select "input[placeholder='Job requests']"
    compose = Rails.root.join("compose.yml").read
    assert_match(/DATUM_API_RATE_LIMIT:/, compose)
    assert_match(/DATUM_MAX_UPLOAD_MB:/, compose)
  end

  test "a field's options change without changing its type" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    patch page_field_path(jobs.table, jobs.price), params: { field: { name: "Cost", options: { symbol: "€", decimals: "0" } } }, as: :json
    assert_response :success
    assert_equal [ "Cost", "€", 0 ], jobs.price.reload.then { [ it.name, it.options["symbol"], it.options["decimals"] ] }
    assert_equal 451, jobs.fence.reload.value(jobs.price).to_i
  end

  private
    def linked_to(href, within: "body") = css_select("#{within} a").select { it["href"] == href }
end
