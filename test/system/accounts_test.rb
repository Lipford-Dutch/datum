require "application_system_test_case"
require_relative "../test_helpers/phone_test_helper"

class AccountsTest < ApplicationSystemTestCase
  include PhoneTestHelper

  test "first run at 360px: set up the owner, sign out, sign in again" do
    [ Page, Member ].each(&:delete_all)
    page.current_window.resize_to(360, 740)

    visit root_path
    assert_selector "h1", text: "Set up datum"
    assert_no_selector "#sidebar"
    assert_phone_ready "setup", ready: "h1" # M14: the phone rules, portrait and landscape
    page.current_window.resize_to(360, 740)

    fill_in "Name", with: "Ann Owner"
    fill_in "Email", with: "ann@example.com"
    fill_in "Password", with: "correct horse battery"
    fill_in "Type it again", with: "correct horse battery"
    click_on "Create owner and sign in"

    assert_text "You are the owner"
    assert_no_sideways_scroll
    click_on "Sign out"

    assert_selector "h1", text: "Sign in"
    assert_no_sideways_scroll
    sign_in_as Member.sole
  ensure
    page.current_window.resize_to(1280, 800)
  end

  test "after signing out, going back shows the sign-in page, never a private page (M14: shared phones)" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    assert_field "Title", with: "Handbook"
    visit page_path(pages(:projects))
    assert_field "Title", with: "Projects"
    click_on "Sign out"
    assert_selector "h1", text: "Sign in"

    page.go_back
    assert_selector "h1", text: "Sign in"
    assert_no_field "Title"
    page.go_back
    assert_selector "h1", text: "Sign in"
    assert_no_field "Title"
    assert_no_text "Handbook"
  end

  test "an owner invites someone, who joins with the copied link" do
    sign_in_as members(:owner)
    click_on "Members"
    select "Viewer", from: "Role"
    click_on "Create invite link"

    link = find(".link-box input").value
    click_on "Copy link"
    assert_selector "button", text: /Copied|Ctrl\+C/
    click_on "Sign out"

    visit link
    assert_text "You are invited as viewer"
    fill_in "Name", with: "Nina New"
    fill_in "Email", with: "nina@example.com"
    fill_in "Password", with: "correct horse battery"
    fill_in "Type it again", with: "correct horse battery"
    click_on "Join and sign in"

    assert_text "Welcome to datum, Nina New"
    assert_no_link "Members"
  end

  test "the members page works at 360px without sideways scroll" do
    sign_in_as members(:owner)
    page.current_window.resize_to(360, 740)
    visit members_path

    assert_selector "h1", text: "Members"
    assert_no_sideways_scroll
    visit account_path
    assert_no_sideways_scroll
  ensure
    page.current_window.resize_to(1280, 800)
  end
end
