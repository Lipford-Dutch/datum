require "test_helper"

# B17: datum's own error pages. A dead public link or form says so in the
# public layout; a member opening a page that is gone or not theirs to see
# gets the app around a page that reads the same either way; every other
# error is a static page in datum's look. Never Rails' stock page.
class ErrorPagesTest < ActionDispatch::IntegrationTest
  STOCK = [ "check the logs", "application owner", "doesn't exist (404", "Not found)", "change you wanted was rejected" ].freeze
  STATIC = %w[400 404 406-unsupported-browser 422 500].freeze

  test "a switched-off or unknown public link, form or page under it says the link is no longer available" do
    link = Sharing.new(members(:owner), pages(:handbook)).create_link
    token = link.token
    Sharing.new(members(:owner), pages(:handbook)).switch_off_link

    [ public_link_page_path(token: token), public_link_page_path(token: "bogus"),
      public_page_path(pages(:handbook), token: "bogus"), public_form_path(token: "bogus") ].each do |path|
      get path
      assert_response :not_found
      assert_select "h1", "This link is no longer available."
      assert_select "main p", /Ask whoever sent it to you for a new link/
      assert_select "#sidebar", count: 0 # the public layout, never the app's
      assert_no_stock_text path
    end
  end


  test "a switched-off form link reads as a form's: its header says nothing about reading" do
    jobs = create_jobs_table
    form = Views::Edit.new(members(:owner), jobs.table).create("layout" => "form", "name" => "Requests").view
    token = Views::Edit.new(members(:owner), jobs.table).switch_on_form_link(form)
    get public_form_path(token: token)
    assert_select ".public-note", "A form · anyone with this link can send it"
    Views::Edit.new(members(:owner), jobs.table).switch_off_form_link(form)

    get public_form_path(token: token)
    assert_response :not_found
    assert_select "h1", "This link is no longer available."
    assert_select ".public-note", "A form"
    assert_no_match(/read only/, response.body)
    post public_form_path(token: token), params: { values: { jobs.name.key => "Shed" } }
    assert_response :not_found
    assert_select ".public-note", "A form"

    get public_link_page_path(token: "bogus")
    assert_select ".public-note", "Shared by public link · read only"
  end
  test "a member opening a page that is gone, or one they may not see, reads the same and links home" do
    Sharing.new(members(:owner), pages(:projects)).restrict
    sign_in_as members(:editor)

    bodies = [ page_path(pages(:projects)), page_path(id: 999_999) ].map do |path|
      get path
      assert_response :not_found
      assert_select "h1", "This page isn't here, or you no longer have access to it."
      assert_select "main a[href='#{root_path}']", "Go to Home"
      assert_select "#sidebar" # the app's own layout
      assert_no_stock_text path
      css_select("main").to_s
    end
    assert_equal bodies.first, bodies.last, "the two cases cannot be told apart"
  end

  test "the static error pages are datum's: plain words, the logo, a way home, the tokens' colors" do
    tokens = Rails.root.join("app/assets/stylesheets/tokens.css").read
    light = tokens[/:root, \[data-theme="light"\] \{(.*?)\}/m, 1]
    dark = tokens[/\[data-theme="dark"\] \{(.*?)\}/m, 1]
    STATIC.each do |name|
      html = Rails.public_path.join("#{name}.html").read
      STOCK.each { assert_no_match(/#{Regexp.escape(it)}/i, html, "#{name}.html has Rails' stock text") }
      assert_match %(aria-label="datum"), html, "#{name}.html shows the logo"
      assert_match %(<a href="/">), html, "#{name}.html has a way home"
      assert_match %(<meta name="color-scheme" content="light dark">), html
      page_light = html[/:root \{ color-scheme: light; (.*?) \}/, 1]
      page_dark = html[/prefers-color-scheme: dark\) \{ :root \{ color-scheme: dark; (.*?) \}/, 1]
      { page_light => light, page_dark => dark }.each do |page, theme|
        assert page, "#{name}.html sets the light and dark colors"
        page.scan(/--([\w-]+): (#\h+);/).each { |token, value| assert_equal theme[/--#{token}: (#\h+)/, 1], value, "#{name}.html's --#{token}" }
      end
    end
  end

  private
    def assert_no_stock_text(path)
      STOCK.each { assert_no_match(/#{Regexp.escape(it)}/i, response.body, "#{path} shows Rails' stock page") }
    end
end
