require "application_system_test_case"

# Once a member is signed out, nothing of their pages stays in sight or comes back
# (app/javascript/signed_in.js and app/controllers/concerns/authentication.rb).
class SignedOutPagesTest < ApplicationSystemTestCase
  NOTE = "You are signed out. Sign in again to go on; what you typed is still here."
  UNKNOWN = "Could not check that you are still signed in. The page is hidden until that is known."
  PRIVATE = "Confidential handbook content 94821"
  TYPED = "Secret unsent draft from Olive 73910"
  NO_STORE = 'Object.defineProperty(window, "localStorage", { get() { throw new DOMException("", "SecurityError") } })'

  setup do
    @owner = members(:owner)
    @editor = members(:editor)
    @handbook = pages(:handbook)
    @projects = pages(:projects)
    @handbook.update!(body: PRIVATE)
    @comment = @handbook.comments.create!(member: @owner, body: "Existing comment")
    @scripts = []
    @undo = []
  end

  teardown do
    @undo&.each(&:call)
    if cdp?
      @scripts&.each { |id| browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: id) }
    end
    (page.windows - [ page.windows.first ]).each(&:close)
    switch_to_window(page.windows.first)
  end

  # Case 5b: Tab left open on a restricted page with Member A's typed text -> Member A signs out & Member B signs in in tab 2 -> return to tab 1
  test "returning to a tab left open after sign-out and another member signing in shows nothing of the first member" do
    vault = Page.add(created_by: @owner, title: "Owner vault")
    vault.update!(restricted: true, body: PRIVATE)

    sign_in_as @owner
    load_in_full page_path(vault)
    assert_text PRIVATE
    type_comment(TYPED, on: vault)
    tab1 = page.current_window

    tab2 = open_new_window
    within_window(tab2) do
      visit page_path(@projects)
      assert_selector "#sidebar_tree a"
      sign_out
      sign_in_as @editor
      assert_selector "summary[aria-label='Account menu']"
    end

    switch_to_window(tab1)
    assert_no_text PRIVATE
    assert_no_text TYPED
    assert_no_text @owner.name
  end

  test "returning to a tab left open on an unrestricted page after sign-out and another member signing in drops the first member's draft and session" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text PRIVATE
    type_comment(TYPED)
    tab1 = page.current_window

    tab2 = open_new_window
    within_window(tab2) do
      visit page_path(@projects)
      assert_selector "#sidebar_tree a"
      sign_out
      sign_in_as @editor
      assert_selector "summary[aria-label='Account menu']"
    end

    switch_to_window(tab1)
    assert_no_text TYPED
    assert_no_selector "summary[aria-label='Account menu']", text: @owner.name
  end

  test "returning to a tab left open after the session ended on the server reloads to sign-in" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text PRIVATE

    Session.delete_all
    come_back
    assert_button "Sign in"
    assert_no_text PRIVATE
  end

  # Case 7b: Turbo frame GET (comment Edit link) after session ended
  test "comment Edit Turbo frame after session ended shows the signed-out note instead of Content missing" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text "Existing comment"

    Session.delete_all
    within("#comment_#{@comment.id}") { click_link "Edit" }
    assert_selector ".signed-out-note[role=alert]", text: NOTE
    assert_no_text "Content missing"
    assert_text "Existing comment"
  end

  # Case 7c: Search Turbo frame (#search_results) after session ended
  test "search Turbo frame after session ended shows the signed-out note instead of Content missing" do
    sign_in_as @owner
    load_in_full page_path(@handbook)

    Session.delete_all
    find("input[name='q']").set("Handbook")
    assert_selector ".signed-out-note[role=alert]", text: NOTE
    assert_no_text "Content missing"
    assert_equal "Handbook", find("input[name='q']").value
  end

  test "signing in again as the same member from the frame note keeps typed text and lets it be sent" do
    with_forgery_protection
    sign_in_as @owner
    load_in_full page_path(@handbook)
    type_comment(TYPED)

    Session.delete_all
    within("#comment_#{@comment.id}") { click_link "Edit" }
    assert_selector ".signed-out-note", text: NOTE

    tab1 = page.current_window
    tab2 = window_opened_by { within(".signed-out-note") { click_link "Sign in" } }
    within_window(tab2) do
      assert_button "Sign in"
      fill_in "Email", with: @owner.email
      fill_in "Password", with: SessionTestHelper::PASSWORD
      click_button "Sign in"
      assert_selector "summary[aria-label='Account menu']"
    end

    switch_to_window(tab1)
    come_back
    assert_no_selector ".signed-out-note"
    assert_text TYPED
    within("#comment_form_#{@handbook.id}") { click_button "Comment" }
    assert_selector ".comment__body", text: TYPED
  end

  test "signing in as a different member from the frame note hides and reloads the first tab without showing the first member's data" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text PRIVATE
    type_comment(TYPED)

    Session.delete_all
    within("#comment_#{@comment.id}") { click_link "Edit" }
    assert_selector ".signed-out-note", text: NOTE

    # The first tab must hide in the background on the storage event (before tab return),
    # and must not let leaving.js block beforeunload while put-away.
    page.execute_script(<<~JS)
      sessionStorage.removeItem("test:hiddenInBackground")
      new MutationObserver(() => {
        if (document.documentElement.classList.contains("put-away") && document.hidden) {
          sessionStorage.setItem("test:hiddenInBackground", "1")
        }
      }).observe(document.documentElement, { attributes: true, attributeFilter: [ "class" ] })
    JS
    tab1 = page.current_window
    tab2 = window_opened_by { within(".signed-out-note") { click_link "Sign in" } }
    within_window(tab2) do
      assert_button "Sign in"
      fill_in "Email", with: @editor.email
      fill_in "Password", with: SessionTestHelper::PASSWORD
      click_button "Sign in"
      assert_selector "summary[aria-label='Account menu']"
    end

    # The first tab hid in the background on storage change, then reloads on return.
    switch_to_window(tab1)
    assert_no_text TYPED
    assert_selector "summary[aria-label='Account menu']"
    assert_text @editor.name
    assert_equal "1", page.evaluate_script("sessionStorage.getItem('test:hiddenInBackground')"),
      "expected the first tab to hide in the background before returning to it"
  end

  test "returning to a tab of the same member does not flicker and makes one check request" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    page.execute_script(<<~JS)
      window.checks = 0
      window.flickered = false
      const observer = new MutationObserver(() => {
        if (document.documentElement.classList.contains("put-away")) window.flickered = true
      })
      observer.observe(document.documentElement, { attributes: true, attributeFilter: [ "class" ] })
      const orig = window.fetch
      window.fetch = (input, options) => {
        if (String(input?.url || input).includes("/session/check")) window.checks += 1
        return orig(input, options)
      }
    JS

    page.execute_script(<<~JS)
      document.dispatchEvent(new Event("visibilitychange"))
      window.dispatchEvent(new Event("focus"))
    JS
    settled { page.evaluate_script("window.checks") >= 1 }
    sleep 0.1
    assert_equal 1, page.evaluate_script("window.checks")
    assert_equal false, page.evaluate_script("window.flickered")
    assert_no_selector "html.put-away"
  end

  test "storage event hides a background tab immediately and beforeunload is not blocked while hidden" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    type_comment(TYPED)

    # Another member's id in storage hides the tab immediately (before any return).
    answer_the_check_with "new Promise(() => {})"
    page.execute_script(<<~JS)
      window.dispatchEvent(new StorageEvent("storage", { key: "datum:signed-in", newValue: "#{@editor.id}" }))
    JS
    assert_selector "html.put-away", visible: :all
    assert_equal "datum", page.title

    # While put-away, leaving.js must not block beforeunload with a browser prompt.
    blocked = page.evaluate_script(<<~JS)
      (() => {
        const e = new Event("beforeunload", { cancelable: true })
        window.dispatchEvent(e)
        return e.defaultPrevented
      })()
    JS
    refute blocked, "leaving.js blocked beforeunload while page was put-away"
  end

  test "returning to a tab while sign-out is navigating to sign-in does not cancel it with a reload" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text PRIVATE

    # Pin the interleaving where sign-out starts location.replace("/session/new") and
    # visibilitychange fires before that navigation commits, while /session/check answers "no"
    # faster than GET /session/new -> 302 -> /. Without a leaving guard, stillSignedIn()
    # calls location.reload() and cancels the navigation, landing back on /pages/handbook.
    answer_the_check_with 'Promise.resolve(new Response("no"))'
    page.execute_script(<<~JS)
      window.__beforeReload = true
      window.dispatchEvent(new StorageEvent("storage", { key: "datum:signed-in", newValue: "nobody" }))
      document.dispatchEvent(new Event("visibilitychange"))
    JS
    wait_for_reload
    assert_current_path root_path
    assert_no_text PRIVATE
  end

  test "when the shared store cannot be written, every return hides until the server answers" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    # Simulate a full store: setItem throws QuotaExceededError even though getItem still reads the old value.
    page.execute_script(<<~JS)
      Storage.prototype.setItem = () => { throw new DOMException("", "QuotaExceededError") }
      Storage.prototype.removeItem = () => { throw new DOMException("", "QuotaExceededError") }
    JS
    within("#sidebar_tree") { click_link "Projects" }
    assert_selector "input[aria-label='Title'][value='Projects']"
    assert_includes page.evaluate_script("document.cookie"), "datum_unshared=1"

    answer_the_check_with "new Promise((done) => setTimeout(done, 250)).then(() => send(input, options))"
    come_back
    assert_selector "html.put-away", visible: :all
    assert_equal "datum", page.title
    assert_no_selector "html.put-away", visible: :all
    assert_selector "input[aria-label='Title'][value='Projects']"
  end

  test "unreachable server notice hides the page, traps Tab and Shift+Tab, and reloads on click or Enter" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    title = page.title
    assert_text PRIVATE

    nobody_can_say
    assert_selector "dialog.put-away-note[role=alertdialog][open]", text: UNKNOWN
    assert_equal "datum", page.title
    assert_no_text PRIVATE
    assert_no_selector "h1"

    if cdp?
      ax = spoken
      assert_includes ax, UNKNOWN
      refute_includes ax, PRIVATE
    end

    # Tab, Shift+Tab, Escape, shortcuts and clicking outside keep focus on the button; focus never rests on BODY.
    assert_on_button
    move_about
    browser.action.send_keys(:escape).perform
    assert_selector "dialog.put-away-note[open]"
    assert_on_button
    browser.action.send_keys("?").perform
    assert_no_selector "dialog#help-sheet[open]", visible: :all
    assert_on_button

    # App shortcuts and keys behind the notice never receive keydown while hidden.
    page.execute_script("window.leakedKey = false; document.addEventListener('keydown', () => { window.leakedKey = true })")
    browser.action.send_keys("/").perform
    assert_equal false, page.evaluate_script("window.leakedKey")
    assert_on_button

    # Restoring connectivity and returning clears the notice and restores the page and title.
    page.execute_script("window.fetch = window.sent")
    come_back
    assert_no_selector ".put-away-note"
    assert_no_selector "html.put-away"
    assert_equal title, page.title
    assert_text PRIVATE
  end

  test "the notice button works by real click and by Enter even right after another press" do
    sign_in_as @owner
    load_in_full page_path(@handbook)

    # First press right after a click is not swallowed by presses.js.
    find("main").click
    nobody_can_say
    assert_selector ".put-away-note button", text: "Load the page again"
    page.execute_script("window.fetch = window.sent; window.__beforeReload = true")
    find(".put-away-note button").click
    wait_for_reload
    assert_no_selector ".put-away-note"
    assert_text PRIVATE

    # Also works by real Enter key.
    assert_selector "#sidebar_tree a"
    nobody_can_say
    assert_selector "dialog.put-away-note[open]", text: UNKNOWN
    assert_on_button
    page.execute_script("window.fetch = window.sent; window.__beforeReload = true")
    page.driver.browser.action.send_keys(:return).perform
    wait_for_reload
    assert_no_selector ".put-away-note"
    assert_text PRIVATE
  end

  test "Back after sign-out shows only sign-in even when a page is kept in bfcache" do
    sign_in_as @owner
    load_in_full page_path(@handbook)
    assert_text PRIVATE

    # Simulate a bfcache restore (pagehide persisted -> pageshow persisted) after session ended.
    Session.delete_all
    page.execute_script(<<~JS)
      window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }))
    JS
    assert_selector "html.put-away", visible: :all
    assert_equal "datum", page.title

    page.execute_script(<<~JS)
      window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }))
    JS
    assert_button "Sign in"
    assert_no_text PRIVATE
  end

  test "hovering a sidebar link before the session ends does not serve a prefetched page on click" do
    sign_in_as @owner
    load_in_full page_path(@projects)

    page.execute_script(<<~JS)
      window.__inflight = 0
      const origFetch = window.fetch.bind(window)
      window.fetch = (...args) => {
        window.__inflight += 1
        return origFetch(...args).finally(() => { window.__inflight -= 1 })
      }
    JS

    find("#sidebar_tree a", text: "Handbook").hover
    page.evaluate_async_script("const done = arguments[0]; setTimeout(() => done(true), 300)")
    settled { page.evaluate_script("window.__inflight") == 0 }

    Session.delete_all
    within("#sidebar_tree") { click_link "Handbook" }
    assert_button "Sign in"
    assert_no_text PRIVATE
  end

  test "signing in after visiting a saved view CSV export or ready workspace export downloads the file" do
    skip "download behavior check requires Chrome CDP" unless cdp?

    dir = Dir.mktmpdir("datum-downloads-")
    @undo << -> { FileUtils.rm_rf(dir) }
    browser.execute_cdp("Browser.setDownloadBehavior", behavior: "allow", downloadPath: dir)

    jobs = create_jobs_table(@owner)
    visit page_view_export_path(jobs.table, jobs.table.default_view)
    assert_current_path new_session_path

    # Bad password re-renders with alert while keeping the saved download destination.
    fill_in "Email", with: @owner.email
    fill_in "Password", with: "wrong password"
    click_button "Sign in"
    assert_text "That email and password do not match an active member."
    assert_presses_work

    fill_in "Email", with: @owner.email
    fill_in "Password", with: SessionTestHelper::PASSWORD
    click_button "Sign in"

    csv = nil
    settled { csv = Dir.glob(File.join(dir, "*.csv")).find { |path| File.size(path).positive? } }
    assert csv, "expected the view CSV export to download after sign-in"
    content = File.read(csv)
    assert_includes content, "Roof"
    assert_includes content, "Fence"

    # Normal navigation after sign-in works, then sign out for the one-time export test.
    visit root_path
    assert_selector "summary[aria-label='Account menu']"
    sign_out

    export = WorkspaceExport.start(@owner)
    export.build
    assert export.reload.ready?

    visit export_download_path(token: export.token)
    assert_current_path new_session_path
    fill_in "Email", with: @owner.email
    fill_in "Password", with: SessionTestHelper::PASSWORD
    click_button "Sign in"

    zip = nil
    settled { zip = Dir.glob(File.join(dir, "*.zip")).find { |path| File.size(path).positive? } }
    assert zip, "expected the ready workspace export to download after sign-in"
    assert_not export.reload.usable?, "expected the one-time export link to be consumed on download"

    visit export_download_path(token: export.token)
    assert_text "This export link cannot be used"
  end

  # Notice button works by real click and by Enter over every kind of dialog and popover Datum has:
  # help sheet, move page dialog, embed picker dialog, confirm dialog, toast popover, and account menu.
  {
    "help sheet dialog" => :open_help_sheet,
    "move page dialog" => :open_move_dialog,
    "embed picker dialog" => :open_embed_dialog,
    "duplicate table dialog" => :open_duplicate_dialog,
    "confirm dialog" => :open_confirm_dialog,
    "toast popover" => :open_toast_popover,
    "account menu" => :open_account_menu_open
  }.each do |kind, opener|
    test "the notice button works by click and Enter over #{kind}" do
      sign_in_as @owner
      expected = send(opener)
      nobody_can_say
      assert_selector "dialog.put-away-note[open]", text: UNKNOWN
      assert_on_button
      move_about

      page.execute_script("window.fetch = window.sent; window.__beforeReload = true")
      find(".put-away-note button").click
      wait_for_reload
      assert_no_selector ".put-away-note"
      assert_text expected

      send opener
      nobody_can_say
      assert_selector "dialog.put-away-note[open]", text: UNKNOWN
      assert_on_button
      page.execute_script("window.fetch = window.sent; window.__beforeReload = true")
      page.driver.browser.action.send_keys(:return).perform
      wait_for_reload
      assert_no_selector ".put-away-note"
      assert_text expected
    end
  end

  private
    def browser = page.driver.browser
    def cdp? = browser.respond_to?(:execute_cdp)

    def load_in_full(path)
      page.execute_script("window.__beforeReload = true; location.href = arguments[0]", path)
      wait_for_reload
      assert_current_path path
      assert_presses_work
      assert_selector "#sidebar_tree a"
    end

    def wait_for_reload
      settled { page.evaluate_script("!window.__beforeReload") }
    end

    def on_every_page(script)
      if cdp?
        @scripts << browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: script)["identifier"]
      else
        # Fallback for Firefox when testing localStorage failure in-page.
        @pending_script = script
      end
    end

    def come_back
      page.execute_script("document.dispatchEvent(new Event('visibilitychange'))")
    end

    def answer_the_check_with(body)
      page.execute_script(<<~JS)
        window.sent ||= window.fetch.bind(window)
        const send = window.sent
        window.fetch = (input, options) => {
          if (String(input?.url || input).includes("/session/check")) return #{body}
          return send(input, options)
        }
      JS
    end

    def nobody_can_say
      answer_the_check_with "Promise.reject(new TypeError())"
      page.execute_script("localStorage.removeItem('datum:signed-in'); document.dispatchEvent(new Event('visibilitychange'))")
    end

    def assert_on_button
      page.document.synchronize do
        unless page.evaluate_script("!!document.activeElement?.closest('.put-away-note button')")
          raise Capybara::ElementNotFound, "Expected focus on .put-away-note button, got #{page.evaluate_script('document.activeElement?.tagName')}"
        end
      end
    end

    def move_about
      keys = browser.action
      keys.send_keys(:tab).perform
      assert_on_button
      keys.key_down(:shift).send_keys(:tab).key_up(:shift).perform
      assert_on_button
      keys.send_keys(:tab).perform
      assert_on_button
      keys.move_to_location(5, 5).click.perform
      assert_on_button
    end

    def spoken
      browser.execute_cdp("Accessibility.getFullAXTree")["nodes"].reject { |node| node["ignored"] }
        .filter_map { |node| node.dig("name", "value") }.join(" ")
    end

    def with_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      @undo << -> { ActionController::Base.allow_forgery_protection = false }
    end

    def open_help_sheet
      load_in_full page_path(@handbook)
      open_account_menu
      click_button "Keyboard shortcuts"
      assert_selector "dialog#help-sheet[open]"
      PRIVATE
    end

    def open_move_dialog
      load_in_full page_path(@handbook)
      find("summary[aria-label='Page actions']").click
      click_button "Move to…"
      assert_selector "dialog[aria-labelledby='move-title'][open]"
      assert_no_selector "#page_move p", text: "Loading…"
      PRIVATE
    end

    def open_embed_dialog
      load_in_full page_path(@handbook)
      click_link "Edit the page"
      assert_button "Insert a view"
      click_button "Insert a view"
      assert_selector "dialog[aria-labelledby^='embed-picker-title-'][open]"
      assert_selector "#embed_picker[complete]", visible: :all
      PRIVATE
    end

    def open_duplicate_dialog
      @table ||= Page.add_table(created_by: @owner, title: "Inventory")
      load_in_full page_path(@table)
      find("summary[aria-label='Page actions']").click
      click_button "Duplicate table…"
      assert_selector "dialog#duplicate-table-dialog[open]"
      "Inventory"
    end

    def open_confirm_dialog
      load_in_full page_path(@handbook)
      within("#comment_#{@comment.id}") { click_button "Delete" }
      assert_selector "dialog.dialog--confirm[open]"
      PRIVATE
    end

    def open_toast_popover
      load_in_full page_path(@handbook)
      page.execute_script(<<~JS)
        const region = document.createElement("section")
        region.className = "toasts toasts--stays"
        region.setAttribute("popover", "manual")
        region.setAttribute("aria-label", "Messages")
        const card = document.createElement("div")
        card.className = "toast"
        card.textContent = "Saved"
        region.append(card)
        document.body.append(region)
        region.showPopover()
      JS
      assert_selector "section.toasts:popover-open"
      PRIVATE
    end

    def type_comment(text, on: @handbook)
      editor = rich_text_editor("#comment_form_#{on.id}")
      editor.click
      browser.action.send_keys(text).perform
      assert_text text
    end

    def open_account_menu_open
      load_in_full page_path(@handbook)
      open_account_menu
      assert_selector "details.header-menu[open]"
      PRIVATE
    end
end
