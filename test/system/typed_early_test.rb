require "application_system_test_case"

# Typed before the page's scripts are ready: saved once they are, and asked
# about on leaving. The form's own controller is held back at the server, as
# on a slow first visit, and what the browser puts back by itself is not saved.
class TypedEarlyTest < ApplicationSystemTestCase
  # Holds back asset files whose path matches, until released.
  module Held
    class << self
      attr_accessor :pattern, :gate
    end

    def call(env)
      gate = Held.gate
      gate.pop(timeout: 30) if gate && env["PATH_INFO"].match?(Held.pattern)
      super
    end
  end
  Propshaft::Server.prepend(Held)

  setup do
    @jobs = create_jobs_table
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    sign_in_as members(:editor)
  end

  teardown do
    release
    page.driver.browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: false)
  end

  test "a title typed early is saved" do
    hold(/autosave_controller/) { open_page @jobs.table }
    fill_in "Title", with: "Jobs this year"
    assert_equal "Jobs", @jobs.table.reload.title
    release
    assert_selector ".save-status", text: /\ASaved\z/
    assert_equal "Jobs this year", @jobs.table.reload.title
  end

  test "a title typed early that would not save is asked about before a view is deleted" do
    Views::Edit.new(members(:owner), @jobs.table).create("layout" => "grid", "name" => "Other")
    hold(/autosave_controller/) { open_page @jobs.table }
    fill_in "Title", with: "Jobs this year"
    page.execute_script(<<~JS, page_path(@jobs.table))
      const send = window.fetch, title = arguments[0]
      window.fetch = (address, options) => new URL(address, location.href).pathname === title && options?.body?.has?.("page[title]") ? Promise.reject(new TypeError("offline")) : send(address, options)
    JS
    release
    assert_selector ".save-status", text: "Not saved."
    find("summary", text: "View options").click
    answer_confirm("Leave without saving?", with: "Cancel") do
      within(".view-options, details[open]", match: :first) { click_on "Delete" }
      # Not answer_confirm: the next question may open before it sees none.
      within("dialog.dialog--confirm[open]", text: "Delete") { click_on "Delete" }
    end
    assert_equal 2, @jobs.table.views.count
    assert_field "Title", with: "Jobs this year"
  end

  test "a row's fields typed early are saved, on its page" do
    hold(/row_form_controller/) { open_page @jobs.roof }
    fill_in "Price", with: "321"
    select "Done", from: "Status"
    release
    assert_selector ".row-form .save-status", text: /\ASaved\z/
    assert_equal [ 321, @jobs.done ], @jobs.roof.reload.then { [ it.value(@jobs.price).to_i, it.value(@jobs.status) ] }
  end

  test "leaving before the form is ready waits for it, and saves what was typed" do
    { @jobs.roof => [ /row_form_controller/, "Price" ], @jobs.table => [ /autosave_controller/, "Title" ] }.each do |target, (pattern, field)|
      hold(pattern) { open_page target }
      fill_in field, with: "654"
      within("#sidebar") { click_on "Handbook" }
      sleep 0.3 # the visit would have started by now
      assert_field field, with: "654"
      release
      assert_field "Title", with: "Handbook"
      assert_no_selector "dialog.dialog--confirm", wait: 0
    end
    assert_equal 654, @jobs.roof.reload.value(@jobs.price).to_i
    assert_equal "654", @jobs.table.reload.title
  end

  test "leaving asks when the form takes too long to be ready, and it can be left" do
    hold(/row_form_controller/) { open_page @jobs.roof }
    before = @jobs.roof.value(@jobs.price)
    fill_in "Price", with: "654"
    answer_confirm("Leave without saving?", with: "Cancel") { within("#sidebar") { click_on "Handbook" } }
    assert_field "Price", with: "654"
    answer_confirm("Leave without saving?", with: "Leave") { within("#sidebar") { click_on "Handbook" } }
    assert_field "Title", with: "Handbook"
    assert_equal before, @jobs.roof.reload.value(@jobs.price)
  end

  test "a body written once its editor is there, before the form is ready, is saved" do
    hold(/autosave_controller/) { open_page pages(:handbook) }
    rich_text_editor(".page-form").click
    rich_text_editor(".page-form").send_keys "Bring the keys"
    release
    assert_selector ".save-status", text: /\ASaved\z/
    assert_equal "Bring the keys", pages(:handbook).reload.body.to_plain_text
  end

  test "a workspace setting chosen early is saved, and opening the page saves nothing" do
    sign_out
    sign_in_as members(:owner)
    workspace = Workspace.current
    workspace.update!(week_start: 0, time_zone: "UTC")
    hold(/setting_controller/) { visit workspace_path }
    find_field("Weeks in calendars start on").click # the driver chooses without a press, as nobody can
    select "Monday", from: "Weeks in calendars start on"
    assert_equal 0, workspace.reload.week_start
    release
    assert_selector ".setting .save-status", text: "Weeks now start on Monday."
    assert_equal [ 1, "UTC" ], workspace.reload.then { [ it.week_start, it.time_zone ] }
    workspace.update!(week_start: 3)
    visit workspace_path
    assert_no_button "Save"
    assert_select "Weeks in calendars start on", selected: "Wednesday"
    sleep 1
    assert_equal [ "", "" ], all(".setting .save-status").map(&:text), "opening it saves nothing"
  end

  test "opening pages saves nothing, whatever kinds of field they hold" do
    [ %w[When date], %w[At date], %w[Notes long_text], %w[Who person], %w[Site url], %w[Done checkbox] ].each do |name, type|
      add_field(@jobs.table, name, type, name == "At" ? { "include_time" => true } : {})
    end
    keys = @jobs.table.reload.fields.index_by(&:name).transform_values(&:key)
    Rows::Write.new(members(:owner)).update(@jobs.roof, { keys["When"] => "2026-01-02", keys["At"] => "2026-01-02T10:00:00", keys["Notes"] => "One\r\nTwo" })
    before = @jobs.roof.reload.updated_at
    [ @jobs.roof, @jobs.fence, @jobs.table, pages(:handbook) ].each do |each|
      visit page_path(each)
      sleep 1 # a save would have started by now
      all(".save-status").each { |status| assert_equal "", status.text }
    end
    assert_equal before, @jobs.roof.reload.updated_at
  end

  test "a reload shows what is stored, not what the browser remembers" do
    visit page_path(@jobs.table)
    hold(/autosave_controller/) { open_page @jobs.table }
    fill_in "Title", with: "Typed and left"
    @jobs.table.update!(title: "Renamed by someone else")
    release_after_reload
    assert_field "Title", with: "Renamed by someone else"
    sleep 1 # a save would have started by now
    assert_equal "Renamed by someone else", @jobs.table.reload.title
  end

  private
    def hold(pattern)
      Held.pattern = pattern
      Held.gate = Queue.new
      yield
    end

    def release
      gate, Held.gate = Held.gate, nil
      gate&.close
    end

    # The page's own load event waits for the held file, so go there without waiting for it.
    def open_page(target)
      visit page_path(target)
    end

    def release_after_reload
      page.driver.browser.navigate.refresh
      release
    end
end
