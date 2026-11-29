require "application_system_test_case"

class PagesTest < ApplicationSystemTestCase
  test "an editor adds a page, names it in place and writes a body that saves without a reload" do
    sign_in_as members(:editor)
    click_on "Add a page"

    assert_field "Title", with: ""
    fill_in "Title", with: "Site visits"
    assert_selector ".save-status", text: "Saved"
    within("#sidebar") { assert_selector "[role=treeitem]", text: "Site visits" }

    find("lexxy-editor [contenteditable]").click
    find("lexxy-editor [contenteditable]").send_keys("Bring the plans")
    assert_selector ".save-status", text: "Saved"
    assert_equal "Bring the plans", Page.find_by!(title: "Site visits").body.to_plain_text

    visit current_path
    assert_selector "lexxy-editor", text: "Bring the plans"
  end

  test "an image added to the body is stored and shown" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))

    find("lexxy-editor [contenteditable]").click
    attach_file Rails.root.join("public/icon.png"), make_visible: true do
      find("lexxy-toolbar [name=image], lexxy-toolbar [data-command=uploadImage]", match: :first).click
    end
    # The upload and the save after it can take a while on a busy machine.
    assert_selector "lexxy-editor img", wait: 15
    assert_selector ".save-status", text: /\ASaved\z/, wait: 15
    assert_equal [ "icon.png" ], pages(:handbook).reload.body.embeds.blobs.map { it.filename.to_s }

    visit current_path
    assert_selector "lexxy-editor img"
    assert_equal 200, page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      fetch(document.querySelector("lexxy-editor img").src).then(response => done(response.status))
    JS
  end

  test "the sidebar works by keyboard alone" do
    sign_in_as members(:viewer)
    tab_to_tree

    assert_focused "Projects"
    send_keys :down
    assert_focused "Handbook"
    send_keys :up
    assert_focused "Projects"

    send_keys :right
    assert_selector "[role=treeitem][aria-expanded=true]", text: "Projects"
    assert_selector "[role=treeitem]", text: "Plans"
    send_keys :right
    assert_focused "Plans"
    send_keys :right
    assert_selector "[role=treeitem]", text: "Drawings"
    send_keys :right
    assert_focused "Drawings"
    send_keys :end
    assert_focused "Handbook"
    send_keys :home
    assert_focused "Projects"
    send_keys :down, :left
    assert_selector "[role=treeitem][aria-expanded=false]", text: "Plans"
    assert_focused "Plans"
    send_keys :left
    assert_focused "Projects"
    send_keys :left
    assert_selector "[role=treeitem][aria-expanded=false]", text: "Projects"
    assert_no_selector "[role=treeitem]", text: "Plans"

    send_keys :right
    assert_selector "[role=treeitem]", text: "Plans"
    send_keys :down, :enter
    assert_selector "h1", text: "Plans"
    assert_selector "[role=treeitem][aria-current=page]", text: "Plans"

    # Expanded branches are remembered across a full reload: Projects open, Plans closed.
    visit root_path
    assert_selector "[role=treeitem][aria-expanded=true]", text: "Projects"
    assert_selector "[role=treeitem][aria-expanded=false]", text: "Plans"
    assert_no_selector "[role=treeitem]", text: "Drawings"
  end

  test "a second browser session sees a rename and a new page without reloading" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))

    using_session(:colleague) do
      sign_in_as members(:viewer)
      assert_selector "turbo-cable-stream-source[connected]", visible: :all
      within("#sidebar") { assert_selector "[role=treeitem]", text: "Handbook" }
    end

    fill_in "Title", with: "Team handbook"
    assert_selector ".save-status", text: "Saved"
    click_on "Add a page inside"
    assert_field "Title", with: ""

    using_session(:colleague) do
      within("#sidebar") do
        assert_selector "[role=treeitem]", text: "Team handbook"
        find("[role=treeitem]", text: "Team handbook").ancestor(".tree__row").find(".tree__toggle").click
        assert_selector "[role=treeitem]", text: "Untitled"
      end
      assert_no_selector "[aria-label^='Add a page']", visible: :all
    end
  end

  test "a page moves from the keyboard with the Move to dialog" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))

    click_on "Move to…"
    select "Plans", from: "Inside"
    select "First", from: "Where"
    click_on "Move"

    assert_text "Handbook is moved."
    assert_equal pages(:plans), pages(:handbook).reload.parent
    assert_equal [ "Projects", "Plans" ], all("nav.breadcrumb a").map(&:text)
  end

  test "a page goes to the trash and comes back" do
    sign_in_as members(:editor)
    visit page_path(pages(:plans))
    click_on "Move to trash"

    assert_text "Plans is in the trash."
    within("#sidebar") { click_on "Trash" }
    within(".list__item", text: "Plans") { click_on "Restore" }

    assert_text "Plans is restored."
    assert_selector "nav.breadcrumb a", text: "Projects"
  end

  private
    # Tab from the top of the page until a tree item has focus. The tree loads
    # after the page, so wait for it first.
    def tab_to_tree
      assert_selector "[role=treeitem][tabindex='0']", text: "Projects"
      30.times do
        break if page.evaluate_script("document.activeElement.getAttribute('role')") == "treeitem"

        send_keys :tab
      end
    end

    def send_keys(*keys)
      page.driver.browser.action.send_keys(*keys).perform
    end

    def assert_focused(name)
      assert_selector "[role=treeitem]:focus", text: name, exact_text: true
    end
end
