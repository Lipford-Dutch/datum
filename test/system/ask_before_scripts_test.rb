require "application_system_test_case"

# A button that asks "are you sure?" does nothing until the script that asks
# is there (ApplicationHelper#button_to, asks_controller.js). Every such button
# in the app is pressed here while the scripts are kept away.
class AskBeforeScriptsTest < ApplicationSystemTestCase
  SCRIPTS = "*/assets/*.js".freeze

  teardown { block_scripts(false) }

  test "no button that asks first acts before the scripts are there, and each does once they are" do
    owner = members(:owner)
    jobs = create_jobs_table
    table = jobs.table
    form = Views::Edit.new(owner, table).create("layout" => "form", "name" => "Ask").view
    Views::Edit.new(owner, table).switch_on_form_link(form)
    grid = table.views.first
    other = Views::Edit.new(owner, table).create("name" => "Every job").view
    sharing = Sharing.new(owner, table)
    sharing.create_view_link(grid)
    sharing.create_view_link(other)
    other.newest_link.update!(revoked_at: Time.current, switched_off_reason: "A field was shown.")
    sharing.create_link
    Sharing.new(owner, pages(:handbook)).restrict
    comment!(owner, pages(:projects))
    create_agent(name: "Working bot")
    create_agent(name: "Resting bot").first.update!(deactivated_at: Time.current)
    rule = create_rule(table, "trigger" => "created", "action" => "set_field", "set_field" => jobs.price.key, "set_value" => "5")
    webhook = create_webhook("https://example.com/hook")
    import = Import.create!(member: owner, state: "running", total: 10, filename: "jobs.csv", format: "csv")

    asking = {
      account_agents_path => [ "Deactivate", "Reactivate Resting bot" ],
      page_path(pages(:projects)) => [ "Delete" ],
      page_view_path(table, form) => [ "Make a new link", "Delete this view" ],
      import_path(import) => [ "Cancel the import" ],
      members_path => [ "Deactivate Eddie Editor", "Remove Eddie Editor" ],
      page_rule_path(table, rule) => [ "Delete" ],
      page_sharing_path(table) => [ "Make a new public link to #{grid.name}", "Switch the public link to Every job back on", "Make a new link" ],
      page_sharing_path(pages(:handbook)) => [ "Remove its own list" ],
      trash_path => [ "Empty the trash", "Delete Old notes for good" ],
      webhook_path(webhook) => [ "Make a new secret", "Delete" ]
    }
    sign_in_as owner
    asking.each { |path, names| assert_waits(path, names) }
    # Parts of the table's page, brought in by script: opened alone they have none.
    moves = [ "Move into Handbook, last", "Move into Handbook, first", "Move here, last, and switch the links off" ]
    assert_waits(edit_page_move_path(table, within: pages(:handbook).id), moves, alone: true)
    assert_waits(edit_page_field_path(table, jobs.price), [ "Delete Price" ], alone: true)
    visit page_path(table)
    find("summary[aria-label='Page actions']").click
    click_on "Move to…"
    within("dialog[open]") { click_on "Handbook" }
    moves.each { assert_button it, disabled: false }
    visit page_path(table)
    find("#fields > summary").click
    find("summary[aria-label='Change Price']").click
    page.scroll_to(find(".field-item__edit[open]")) # its part loads once it is on the screen
    assert_button "Delete Price", disabled: false

    sign_out
    sign_in_as members(:editor)
    assert_waits(trash_path, [ "Empty what you can", "Delete Old notes for good" ])

    block_scripts(false)
    visit page_rule_path(table, rule)
    answer_confirm("Delete the rule", with: "Cancel") { click_on "Delete" }
    assert Rule.exists?(rule.id)
    answer_confirm("Delete the rule", with: "Delete") { click_on "Delete" }
    assert_heading :h1, "Rules"
    assert_text "No rules on Jobs yet."
  end

  test "with scripts off, the page says why its buttons stay grey" do
    sign_in_as members(:owner)
    visit members_path
    assert_no_text "Scripts are off"
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: true)
    page.visit members_path
    assert_text "Scripts are off in this browser, so buttons that ask before they act stay grey."
    assert_button "Deactivate Eddie Editor", disabled: true
  ensure
    page.driver.browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: false)
  end

  private
    # Opens path with its scripts kept away and presses, with the mouse and
    # with the keyboard, everything on it that asks first.
    def assert_waits(path, names, alone: false)
      block_scripts(true)
      page.visit path # visit itself would wait for the live updates, which are script
      labels = page.evaluate_script("[...document.querySelectorAll('form[data-turbo-confirm] button')].map(it => it.ariaLabel || it.textContent.trim())")
      assert_empty names - labels, "on #{path}, which has #{labels}"

      sent = writes do
        labels.each_index do |place|
          button = page.evaluate_script("document.querySelectorAll('form[data-turbo-confirm] button')[arguments[0]]", place)
          page.execute_script(<<~JS, button)
            for (let at = arguments[0]; at; at = at.parentElement) if (at.matches("details")) at.open = true
            arguments[0].scrollIntoView({ block: "center" })
          JS
          button.native.click
          page.execute_script("arguments[0].focus()", button)
          page.driver.browser.action.send_keys(:enter).perform
        rescue Selenium::WebDriver::Error::StaleElementReferenceError
          flunk "#{labels[place]} on #{path} acted without asking"
        end
        assert_current_path path
        assert_nil page.evaluate_script("window.Turbo"), "the scripts were kept away"
      end
      assert_empty sent, "on #{path}"

      block_scripts(false)
      return if alone

      visit path
      labels.uniq.each { |label| assert_selector :button, label, disabled: false, visible: :all, minimum: 1 }
      assert_no_selector "form[data-turbo-confirm] button:disabled", visible: :all
    end

    # The requests that change something, made while the block runs.
    def writes
      sent = []
      record = ->(*, payload) { sent << "#{payload[:method]} #{payload[:path]}" unless payload[:method] == "GET" }
      ActiveSupport::Notifications.subscribed(record, "start_processing.action_controller") { yield }
      sent
    end

    def block_scripts(on)
      browser = page.driver.browser
      browser.execute_cdp("Network.enable")
      browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: on)
      browser.execute_cdp("Network.setBlockedURLs", urls: on ? [ SCRIPTS ] : [])
    end
end
