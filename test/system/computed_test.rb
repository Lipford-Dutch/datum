require "application_system_test_case"

# Links, lookups, rollups and formulas in a real browser: the link editor,
# the formula editor as the member types, and worked-out values reaching
# another member's grid without a reload.
class ComputedTest < ApplicationSystemTestCase
  setup do
    @shop = create_shop
  end

  test "the link editor finds a row by title, links it, and makes a row from what was typed" do
    sign_in_as members(:editor)
    visit page_path(@shop.customers)
    enter_grid
    go_to "Birch Homes", "Jobs"
    send_keys :enter
    assert_selector ".grid-editor [role=listbox] [role=option]", text: "Deck"
    send_keys "fen"
    assert_selector ".grid-editor [role=option]", text: "Fence"
    send_keys :enter
    wait_for { Array(@shop.value(@shop.birch, "Jobs")).include?(@shop.fence.id) }
    assert_equal [ @shop.birch.id ], @shop.value(@shop.fence, "Customer"), "a job takes one customer, so it moved"

    find(".grid-editor input").send_keys([ SELECT_ALL, "a" ], :backspace, "Gazebo")
    assert_selector ".grid-editor [role=option]", text: "Add a row “Gazebo” to Jobs"
    send_keys :down, :enter
    wait_for { Page.rows.exists?(parent: @shop.jobs, title: "Gazebo") }
    gazebo = Page.rows.find_by!(parent: @shop.jobs, title: "Gazebo")
    wait_for { Array(@shop.value(@shop.birch, "Jobs")).include?(gazebo.id) }
    send_keys :escape
    assert_selector cell_selector(@shop.customers, "Birch Homes", "Jobs") + " .chip--link", text: "Gazebo"
    assert_selector "[role=columnheader] .grid-head__icon--computed", minimum: 1
  end

  test "the formula editor shows the engine's sentence as the member types, a preview, and saves the formula" do
    sign_in_as members(:editor)
    visit page_path(@shop.jobs)
    enter_grid
    find("[role=columnheader][aria-label='Add a field']").click
    fill_in "Name", with: "Margin"
    find("select[aria-label=Type]").select("Formula")
    input = find(".formula-editor__input")
    input.send_keys("{Price} *")
    assert_selector ".formula-editor__status--error", text: "The formula ends too soon"
    assert_selector ".formula-editor__marked mark"
    click_on "Qty"
    assert_selector ".formula-editor__status", text: "Gives a number."
    assert_selector ".formula-editor__preview td", text: "50"
    find(".formula-editor__list button", exact_text: "ROUND").hover
    assert_selector ".formula-editor__help", text: Computed::Help.for("ROUND")
    click_on "Add field"

    assert_selector "[role=columnheader]", text: "Margin"
    assert_selector cell_selector(@shop.jobs, "Deck", "Margin"), text: "50"
  end

  test "a change reaches another member's grid through a formula and a rollup, without a reload" do
    using_session(:owner) do
      sign_in_as members(:owner)
      visit page_path(@shop.customers)
      assert_selector "[data-live=connected]"
      assert_selector cell_selector(@shop.customers, "Acme Builders", "Total"), text: "150"
    end
    Rows::Write.new(members(:editor)).update(Page.find(@shop.deck.id), { @shop.key("Qty") => "6" })
    using_session(:owner) do
      assert_selector cell_selector(@shop.customers, "Acme Builders", "Total"), text: "175"
    end
  end

  private
    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=grid] :focus"
    end

    def column_of(name)
      find("[role=columnheader][aria-colindex]", exact_text: name)["aria-colindex"] # retries if the header is drawn anew
    end

    def cell_selector(table, title, field_name)
      row = Page.rows.find_by!(parent: table, title: title)
      "[role=row][data-row='#{row.id}'] [aria-colindex='#{column_of(field_name)}']"
    end

    def go_to(title, field_name)
      row = Page.rows.find_by!(title: title)
      target_line = find("[role=row][data-row='#{row.id}']")["aria-rowindex"].to_i
      target_col = column_of(field_name).to_i
      cell = find("[role=grid] .grid-cell--active")
      line, col = cell.find(:xpath, "..")["aria-rowindex"].to_i, cell["aria-colindex"].to_i
      send_keys(*([ line < target_line ? :down : :up ] * (target_line - line).abs))
      send_keys(*([ col < target_col ? :right : :left ] * (target_col - col).abs))
      assert_selector ".grid-cell--active[aria-colindex='#{target_col}']"
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end
