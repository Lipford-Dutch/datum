require "test_helper"

# A table embedded in a page seen through a public link shows each type of
# field as the table's own public page does (PublicValuesHelper).
class PublicEmbedValuesTest < ActionDispatch::IntegrationTest
  test "every type of field reads the same in the embed as on the table's public page" do
    owner = members(:owner)
    projects = pages(:projects)
    shop = create_shop
    [ shop.jobs, shop.customers ].each { it.update!(parent: projects) }
    values = { "Notes" => [ "long_text", "Two\nlines" ], "Rate" => [ "percent", "12.5" ], "Paid" => [ "checkbox", "true" ], "Sent" => [ "checkbox", nil ],
      "Due" => [ "date", "2027-02-08" ], "Meet" => [ "date", "2027-02-08 14:02", { "include_time" => true } ],
      "Status" => [ "single_select", "Open", { "choices" => %w[Open Done] } ], "Tags" => [ "multi_select", %w[Red Blue], { "choices" => %w[Red Blue] } ],
      "Site" => [ "url", "https://example.com/a" ], "Email" => [ "email", "a@example.com" ], "Phone 2" => [ "phone", "555 0100" ],
      "Files" => [ "attachment", [ Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt") ] ],
      "Text" => [ "text", "Plain <b>" ], "Lead" => [ "person", members(:editor).id ] }
    keys = values.to_h { |name, (type, value, options)| [ add_field(shop.jobs, name, type, options || {}).key, value ] }
    { "No" => "autonumber", "Made" => "created_time", "Changed" => "updated_time" }.each { |name, type| add_field(shop.jobs, name, type) }
    result = Rows::Write.new(owner).update(Page.find(shop.deck.id), keys)
    assert result.ok?, result.problems.to_sentence
    assert_empty Field::TYPES - shop.jobs.fields.reload.map(&:type) - %w[rollup], "add each type here" # Customers has the rollup

    embeds = [ shop.jobs, shop.customers ].map do |table|
      %(<action-text-attachment sgid="#{table.views.first.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>)
    end
    projects.update!(body: embeds.join)
    token = Sharing.new(owner, projects).create_link.token

    get public_link_page_path(token: token)
    shown = css_select(".embed").map { cells(it) }
    [ shop.jobs, shop.customers ].each_with_index do |table, index|
      get public_page_path(table, token: token)
      page = cells(css_select(".public-rows").first)
      assert_operator page.size, :>=, 3
      assert_equal page, shown[index]
    end
    assert_no_match "Eddie Editor", response.body
  end

  test "a field from a table the link does not reach shows nothing of it" do
    shop = create_shop
    shop.jobs.update!(parent: pages(:projects))
    pages(:projects).update!(body: %(<action-text-attachment sgid="#{shop.jobs.views.first.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>))
    get public_link_page_path(token: Sharing.new(members(:owner), pages(:projects)).create_link.token)
    shown = cells(css_select(".embed").sole)
    assert_equal [ "", "", "50.00" ], shown.values_at("Customer", "Customer phone", "Amount")
    assert_select ".embed .public-rows__note", "Customer and Customer phone come from tables this link does not show."
    assert_no_match(/Acme|555 0100/, response.body)
  end

  private
    # The first row's cells by their field's name.
    def cells(table)
      names = table.css("thead th").map(&:text)
      names.zip(table.at_css("tbody tr").element_children.map { it.inner_html.strip }).to_h
    end
end
