require "application_system_test_case"

# A row's page and side panel save each field as it changes (#73): what is
# typed is never lost, by closing, by leaving, or to someone else's change.
class RowAutosaveTest < ApplicationSystemTestCase
  setup { @jobs = create_jobs_table }

  test "in the panel a field saves as it changes, the grid shows it, and what is worked out from it is drawn" do
    add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
    notes = add_field(@jobs.table, "Notes", "long_text")
    sign_in_as members(:editor)
    open_panel @jobs.roof
    within ".row-panel" do
      assert_no_button "Save"
      fill_in "Price", with: "100"
      select "Done", from: "Status"
      assert_selector ".save-status", text: /\ASaved\z/
      assert_text "200"
      fill_in "Notes", with: "Typed, and left alone" # no key or click after it
      wait_for { @jobs.roof.reload.value(notes) == "Typed, and left alone" }
      fill_in "Name", with: "New roof\n"
    end
    assert_selector "[role=row] .grid-cell__title", text: "New roof"
    assert_selector "[role=gridcell]", text: "$100.00"
    assert_equal [ 100, @jobs.done ], @jobs.roof.reload.then { [ it.value(@jobs.price).to_i, it.value(@jobs.status) ] }
    assert_equal 1, Change.where(page: @jobs.roof, field_key: @jobs.price.key, member: members(:editor)).count
  end

  test "closing at once, or opening another row, keeps what was just typed" do
    sign_in_as members(:editor)
    open_panel @jobs.roof
    within(".row-panel") { fill_in "Price", with: "777" }
    click_on "Close"
    assert_no_selector ".row-panel"
    assert_equal 777, @jobs.roof.reload.value(@jobs.price).to_i

    open_panel @jobs.roof, visit: false
    within(".row-panel") { fill_in "Price", with: "778" }
    open_panel @jobs.fence, visit: false
    within(".row-panel") { assert_field "Price", with: "450.50" }
    assert_equal 778, @jobs.roof.reload.value(@jobs.price).to_i
  end

  test "what cannot be saved holds the panel open until the member says so" do
    sign_in_as members(:editor)
    open_panel @jobs.roof
    within(".row-panel") { fill_in "Price", with: "lots" }
    click_on "Close"
    within("dialog.dialog--confirm") do
      assert_text "Close without saving?"
      assert_text "Price is not a number"
      assert_selector "button:focus", text: "Cancel"
      click_on "Cancel"
    end
    within(".row-panel") do
      assert_field "Price", with: "lots"
      assert_selector ".form-card__problem", text: "Price is not a number"
    end
    assert_presses_work
    answer_confirm(with: "Close without saving") { click_on "Close" }
    assert_no_selector ".row-panel"
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price).to_i
  end

  test "a value someone else changed first is asked about: keep mine, or use theirs" do
    sign_in_as members(:editor)
    visit page_path(@jobs.roof)
    [ %w[2000 55], %w[3000 66] ].zip([ "Keep mine", "Use theirs" ]).each do |(theirs, mine), answer|
      Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.price.key => theirs })
      fill_in "Price", with: "#{mine}\t"
      assert_selector ".form-card__problem", text: /changed/i
      assert_equal theirs.to_i, @jobs.roof.reload.value(@jobs.price).to_i
      click_on answer
      assert_no_selector ".form-card__problem"
      visit page_path(@jobs.roof)
      assert_field "Price", with: answer == "Keep mine" ? "55.00" : "3000.00"
    end
  end

  test "leaving the page by a link saves the field still being typed" do
    sign_in_as members(:editor)
    visit page_path(@jobs.roof)
    fill_in "Price", with: "321"
    within(".breadcrumb") { click_on "Jobs" }
    assert_selector "[role=gridcell]", text: "$321.00"
    assert_equal 321, @jobs.roof.reload.value(@jobs.price).to_i
  end

  test "titles to link are added once, and a file too large is refused at once" do
    ENV["DATUM_MAX_UPLOAD_MB"] = "1"
    parts = Page.add_table(created_by: members(:owner), title: "Parts")
    link = add_field(@jobs.table, "Parts", "link", { "table" => parts.id, "many" => true })
    photos = add_field(@jobs.table, "Photos", "attachment")
    Rows::Write.new(members(:owner)).create(parts, parts.fields.first.key => "Nails")
    sign_in_as members(:editor)
    visit page_path(@jobs.roof)
    click_on "Choose rows of Parts"
    within("[role=dialog]") do
      click_on "Nails"
      # Marked where it is, not drawn again: focus stays on it, so Escape reaches the panel.
      assert_selector "button[aria-pressed=true]:focus", text: "Nails"
    end
    find("[role=dialog] button:focus").send_keys :escape
    assert_no_selector "[role=dialog]"
    wait_for { @jobs.roof.reload.value(link)&.size == 1 }
    select "Done", from: "Status"
    wait_for { @jobs.roof.reload.value(@jobs.status) == @jobs.done }
    assert_equal 1, @jobs.roof.value(link).size

    Tempfile.create([ "big", ".txt" ]) do |big|
      big.write("x" * (1.megabyte + 1))
      big.flush
      attach_file "Add files", big.path
      assert_selector ".form-card__problem", text: "larger than 1 MB"
    end
    attach_file "Add files", Rails.root.join("public/icon.png")
    assert_checked_field "Keep icon.png"
    assert_no_selector ".form-card__problem"
    assert_equal 1, @jobs.roof.reload.files.count
    assert_not_nil @jobs.roof.value(photos)
  ensure
    ENV.delete("DATUM_MAX_UPLOAD_MB")
  end

  # #106: the row read again after one field saved could land after the
  # member had acted in another, and draw that field afresh: the sentence for
  # a file too large went, and a file chosen then was chosen in an input no
  # longer on the page. The read is held here until both have happened.
  test "a row read again after a save leaves a refused file's sentence, and a file chosen meanwhile, where they are" do
    ENV["DATUM_MAX_UPLOAD_MB"] = "1"
    photos = add_field(@jobs.table, "Photos", "attachment")
    sign_in_as members(:editor)
    visit page_path(@jobs.roof)
    hold_row_reads

    select "Done", from: "Status"
    settled { page.evaluate_script("window.heldReads.length").positive? }
    assert page.evaluate_script("window.heldReads.length").positive?, "the read after the save is held"
    Tempfile.create([ "big", ".txt" ]) do |big|
      big.write("x" * (1.megabyte + 1))
      big.flush
      attach_file "Add files", big.path
      assert_selector ".form-card__problem", text: "larger than 1 MB"
    end
    page.execute_script("window.chosenIn = document.querySelector('input[type=file]'); window.releaseReads()")
    assert_selector "[data-row-form-target=status]", text: "Saved"
    assert_selector ".form-card__problem", text: "larger than 1 MB"
    assert page.evaluate_script("window.chosenIn.isConnected"), "the input a file is chosen in is still the page's"

    attach_file "Add files", Rails.root.join("public/icon.png")
    assert_checked_field "Keep icon.png"
    assert_no_selector ".form-card__problem"
    assert_equal 1, @jobs.roof.reload.files.count
    assert_not_nil @jobs.roof.value(photos)
    assert_equal @jobs.done, @jobs.roof.value(@jobs.status)
  ensure
    ENV.delete("DATUM_MAX_UPLOAD_MB")
  end

  private
    # The row's page reads the row again after each save; from here on each
    # read waits until window.releaseReads() lets them go, and reads after
    # that go at once.
    def hold_row_reads
      page.execute_script(<<~JS)
        window.heldReads = []
        window.releaseReads = () => { window.holding = false; window.heldReads.splice(0).forEach(go => go()) }
        window.holding = true
        const fetch = window.fetch
        window.fetch = (url, options = {}) => {
          if (!window.holding || (options.method || "GET") !== "GET" || options.headers?.["Turbo-Frame"] !== "row_panel") return fetch(url, options)
          return new Promise(go => window.heldReads.push(go)).then(() => fetch(url, options))
        }
      JS
    end

    def open_panel(row, visit: true)
      visit(page_path(@jobs.table)) if visit
      find("[role=row][data-row='#{row.id}']").hover
      click_on "Open #{row.reload.title}"
      within(".row-panel") { assert_field "Name", with: row.title }
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end
