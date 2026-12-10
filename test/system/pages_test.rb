require "application_system_test_case"

class PagesTest < ApplicationSystemTestCase
  test "an editor adds a page, names it in place and writes a body that saves without a reload" do
    sign_in_as members(:editor)
    click_on "Add a page"

    assert_field "Title", with: ""
    fill_in "Title", with: "Site visits"
    assert_selector ".save-status", text: "Saved"
    within("#sidebar") { assert_selector "[role=treeitem]", text: "Site visits" }

    find(".page-form lexxy-editor [contenteditable]").click
    find(".page-form lexxy-editor [contenteditable]").send_keys("Bring the plans")
    assert_selector ".save-status", text: "Saved"
    assert_equal "Bring the plans", Page.find_by!(title: "Site visits").body.to_plain_text

    # Read once there is something to read; "Edit" turns to the editor in place, and "Done" back, saved.
    visit current_path
    assert_selector ".page-body", text: "Bring the plans"
    assert_no_selector ".page-form lexxy-editor"
    click_on "Edit the page"
    find(".page-form lexxy-editor [contenteditable]", text: "Bring the plans").send_keys(" and the keys")
    click_on "Done editing the page"
    assert_selector ".page-body", text: /Bring the plans/
    assert_no_selector ".page-form lexxy-editor"
    assert_includes Page.find_by!(title: "Site visits").body.to_plain_text, "and the keys"
    assert_selector ".body-head a:focus", text: "Edit"
  end

  test "an image added to the body is stored and shown" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))

    find(".page-form lexxy-editor [contenteditable]").click
    attach_file Rails.root.join("public/icon.png"), make_visible: true do
      find("lexxy-toolbar [name=image], lexxy-toolbar [data-command=uploadImage]", match: :first).click
    end
    # The upload and the save after it can take a while on a busy machine.
    assert_selector ".page-form lexxy-editor img", wait: 15
    assert_selector ".save-status", text: /\ASaved\z/, wait: 15
    assert_equal [ "icon.png" ], pages(:handbook).reload.body.embeds.blobs.map { it.filename.to_s }

    visit current_path
    assert_selector ".page-body img"
    assert_equal 200, page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      fetch(document.querySelector(".page-body img").src).then(response => done(response.status))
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
      assert_selector "turbo-cable-stream-source[connected]", visible: :all, count: 2
      within("#sidebar") do
        find("[role=treeitem]", text: "Handbook").ancestor(".tree__row").find(".tree__toggle").click
        assert_text "No pages inside"
      end
    end

    fill_in "Title", with: "Team handbook"
    assert_selector ".save-status", text: "Saved"
    within(".page-actions") do
      find("summary", text: "Add").click
      click_on "Add a page inside"
    end
    assert_field "Title", with: ""

    # The open branch reloads itself on the signal; nothing is clicked.
    using_session(:colleague) do
      within("#sidebar") do
        assert_selector "[role=treeitem]", text: "Team handbook"
        assert_selector "[role=treeitem]", text: "Untitled"
        assert_no_text "No pages inside"
      end
      assert_no_selector "[aria-label^='Add a page']", visible: :all
    end
  end

  test "two members writing in one page: the later save is told, and chooses whose text to keep" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    assert_selector ".page-form lexxy-editor [contenteditable]"

    using_session(:owner) do
      sign_in_as members(:owner)
      visit page_path(pages(:handbook))
      write "Owner's plan"
      assert_selector ".save-status", text: /\ASaved\z/
    end

    write "Editor's notes"
    assert_text "Someone else changed this page while you were writing"
    assert_selector ".save-status", text: "Not saved: someone else changed this page."
    assert_equal "Owner's plan", pages(:handbook).reload.body.to_plain_text
    assert_selector ".page-form lexxy-editor", text: "Editor's notes"

    click_on "Keep mine"
    assert_selector ".save-status", text: /\ASaved\z/
    assert_equal "Editor's notes", pages(:handbook).reload.body.to_plain_text

    using_session(:owner) do
      write " and more"
      assert_text "Someone else changed this page while you were writing"
      click_on "Load their version"
      assert_selector ".page-body", text: "Editor's notes"
      assert_no_text "Someone else changed this page"
    end
  end

  test "a page moves from the keyboard with the Move to dialog" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))

    find("summary[aria-label='Page actions']").click
    click_on "Move to…"
    within("dialog") do
      click_on "Projects"
      click_on "Plans"
      click_on "Move into Plans, first"
    end

    assert_text "Handbook is moved."
    assert_equal pages(:plans), pages(:handbook).reload.parent
    assert_equal [ "Projects", "Plans" ], all("nav.breadcrumb a").map(&:text)
  end

  # The earliest a member can pick a page: in the same moment the dialog's
  # list appears, before the frame has finished rendering it. The click is
  # made from the DOM change that shows the list, so the timing is fixed.
  test "the Move to dialog opens a branch picked the moment its list appears" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    execute_script(<<~JS)
      const frame = document.getElementById("page_move")
      new MutationObserver((_, observer) => {
        const link = [ ...frame.querySelectorAll("a") ].find(a => a.textContent.includes("Projects"))
        if (link) { observer.disconnect(); link.click() }
      }).observe(frame, { childList: true, subtree: true })
    JS

    find("summary[aria-label='Page actions']").click
    click_on "Move to…"

    within("dialog") { assert_link "Plans" }
  end

  test "a page goes to the trash and comes back" do
    sign_in_as members(:editor)
    visit page_path(pages(:plans))
    find("summary[aria-label='Page actions']").click
    click_on "Move to trash"

    assert_text "Plans is in the trash."
    within("#sidebar") { click_on "Trash" }
    within(".list__item", text: "Plans") { click_on "Restore" }

    assert_text "Plans is restored."
    assert_selector "nav.breadcrumb a", text: "Projects"
  end

  private
    def write(text)
      editor = find(".page-form lexxy-editor [contenteditable]")
      editor.click
      editor.send_keys(text)
    end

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
