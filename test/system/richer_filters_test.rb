require "application_system_test_case"

# #77 in the filter panel: linked rows picked by title, "Me" on one shared
# view for two members, relative dates, and matching any filter instead of
# all of them.
class RicherFiltersSystemTest < ApplicationSystemTestCase
  setup do
    @shop = create_shop
    @owner_field = @shop.fields["Owner"] = add_field(@shop.jobs, "Owner", "person")
    @due = @shop.fields["Due"] = add_field(@shop.jobs, "Due", "date")
    gate = Rows::Write.new(members(:owner)).create(@shop.jobs, @shop.key("Job name") => "Gate", @shop.key("Customer") => [ @shop.birch.id ]).row
    today = Clock.today
    write_values(@shop, @shop.deck, { "Owner" => members(:owner).id, "Due" => (today - 3).iso8601 })
    write_values(@shop, @shop.fence, { "Owner" => members(:editor).id, "Due" => today.iso8601 })
    write_values(@shop, gate, { "Owner" => members(:editor).id, "Due" => (today + 20).iso8601 })
  end

  test "filtering by a linked row, picked by its title" do
    sign_in_as members(:viewer)
    visit page_path(@shop.jobs)
    assert_text "3 rows"
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Customer", from: "Field"
      select "has any of", from: "Operator"
      fill_in "Find a row", with: "birch"
      assert_selector "select[aria-label=Value] option", text: "Birch Homes"
      assert_no_selector "select[aria-label=Value] option", text: "Acme Builders"
      select "Birch Homes", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "1 row"
    assert_titles %w[Gate]

    # Opened again, the row is named by its title, not its id.
    click_on "Filter: 1"
    within("[role=dialog][aria-label=Filters]") do
      fill_in "Find a row", with: ""
      assert_selector "select[aria-label=Value] option:checked", text: "Birch Homes"
      select "has none of", from: "Operator"
      select "Acme Builders", from: "Value"
    end
    send_keys :escape
    assert_titles %w[Gate]
  end

  test "Me: one view saved for everyone shows each member their own rows" do
    sign_in_as members(:owner)
    visit page_path(@shop.jobs)
    assert_selector "[data-live=connected]"
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Owner", from: "Field"
      select "is", from: "Operator"
      select "Me (whoever is looking)", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_titles %w[Deck]
    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_equal [ { "field" => @owner_field.key, "op" => "is", "value" => "me" } ], @shop.jobs.default_view.reload.filters

    using_session(:editor) do
      sign_in_as members(:editor)
      visit page_path(@shop.jobs)
      assert_text "2 rows"
      assert_titles %w[Fence Gate]
    end
  end

  test "relative dates, and matching any filter, from the keyboard" do
    sign_in_as members(:editor)
    visit page_path(@shop.jobs)
    assert_text "3 rows"
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Due", from: "Field"
      select "is", from: "Operator"
      select "Before today (overdue)", from: "Value"
      assert_no_selector "select[aria-label=Match]", visible: true
    end
    assert_titles %w[Deck]

    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      all("select[aria-label=Field]").last.select("Due")
      all("select[aria-label=Operator]").last.select("is")
      all("select[aria-label=Value]").last.select("Today")
      assert_text "and"
    end
    assert_text "No rows match this view's filters."

    within("[role=dialog][aria-label=Filters]") do
      # "any of these filters", from the keyboard: typed, which picks the
      # option on every system (a down arrow opens the popup on macOS).
      find("select[aria-label=Match]").send_keys("an")
      assert_equal "any", find("select[aria-label=Match]").value
      assert_text "or"
    end
    assert_titles %w[Deck Fence]
    send_keys :escape
    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_equal [ { "any" => [ { "field" => @due.key, "op" => "within", "value" => "overdue" }, { "field" => @due.key, "op" => "within", "value" => "today" } ] } ],
      @shop.jobs.default_view.reload.filters
    assert_button "Filter: 2"
  end

  private
    def assert_titles(expected)
      titles = -> {
        page.evaluate_script(<<~JS)
          [ ...document.querySelectorAll("[role=row][data-row]") ].filter(row => row.dataset.row)
            .sort((a, b) => Number(a.getAttribute("aria-rowindex")) - Number(b.getAttribute("aria-rowindex")))
            .map(row => row.querySelector(".grid-cell__title")?.textContent)
        JS
      }
      deadline = Time.current + Capybara.default_max_wait_time
      sleep 0.05 until titles.() == expected || Time.current > deadline
      assert_equal expected, titles.()
    end
end
