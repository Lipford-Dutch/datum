require "test_helper"

# The logo in the app (docs/DESIGN.md §8): the mark before the wordmark in
# the header, the full logo on the sign-in page and on a public form, each
# inlined with its colors from the tokens (no hex), and in the README.
class LogoTest < ActionDispatch::IntegrationTest
  test "signed in, the header's wordmark has the mark before it, decorative, in brand" do
    sign_in_as members(:editor)
    get root_path
    assert_select "header a.wordmark[href='/']", text: "datum" do
      assert_select "svg.logo.logo--mark[aria-hidden=true][viewBox='0 0 32 32'] path.logo__mark", count: 1
      assert_select "svg[role], svg[fill], path[fill]", count: 0
    end
  end

  test "the sign-in page shows the full logo, named datum, its mark and word coloured by tokens" do
    get new_session_path
    assert_select "main .signed-out__wordmark svg.logo.logo--full[role=img][aria-label=datum]" do
      assert_select "path.logo__mark", count: 1
      assert_select "path.logo__word", count: 1
      assert_select "path[fill]", count: 0
    end
  end

  test "a public form shows the full logo" do
    jobs = create_jobs_table
    form = Views::Edit.new(members(:owner), jobs.table).create("layout" => "form", "name" => "Job requests").view
    sign_in_as members(:editor)
    post page_view_form_link_path(jobs.table, form)
    url = flash[:link]
    sign_out
    get url
    assert_response :success
    assert_select "header .public-logo svg.logo--full[aria-label=datum] path.logo__word"
  end

  test "the logo's colors are the tokens' brand and ink, so the on-dark files match the dark theme" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    assert_includes css, ".logo__mark { fill: var(--brand); }"
    assert_includes css, ".logo__word { fill: var(--ink); }"
    { "datum-logo" => :light, "datum-logo-on-dark" => :dark }.each do |name, theme|
      fills = Rails.root.join("app/assets/images/#{name}.svg").read.scan(/fill="(#\h+)"/).flatten
      assert_equal [ Tokens.color("brand", theme), Tokens.color("ink", theme) ], fills, name
    end
  end

  test "the README opens with the logo, light and dark" do
    top = Rails.root.join("README.md").read.lines.first(5).join
    assert_includes top, %(<source media="(prefers-color-scheme: dark)" srcset="app/assets/images/datum-logo-on-dark.svg">)
    assert_includes top, %(<img src="app/assets/images/datum-logo.svg" alt="datum")
  end
end
