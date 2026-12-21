require "test_helper"

# #100: the workspace's settings have a screen of their own, for owners, in
# the account menu; Members keeps people, invites and roles only.
class WorkspacesControllerTest < ActionDispatch::IntegrationTest
  test "an owner finds the Workspace screen in the account menu, with every setting" do
    sign_in_as members(:owner)
    get root_path
    assert_select ".header-menu a.menu__item[href=?]", workspace_path, text: "Workspace"

    get workspace_path
    assert_response :success
    assert_select "h1", "Workspace"
    assert_select "form[action=?] select[name='workspace[week_start]'] option[selected]", workspace_path, "Sunday"
    assert_select "form[action=?] select[name='workspace[time_zone]'] option[selected][value='Etc/UTC']", workspace_path
    assert_select "label", "Weeks in calendars start on"
    assert_select "label", "Time zone, for every date and time"
    assert_select "input[type=submit][value=Save]", 2, "a plain Save button for each, without JavaScript"
    assert_select "form[data-controller=setting]", 2
  end

  test "an editor and a viewer get no Workspace item and the usual refusal at the address" do
    %i[editor viewer].each do |role|
      sign_in_as members(role)
      get root_path
      assert_select "a[href=?]", workspace_path, count: 0
      get workspace_path
      assert_response :not_found
      patch workspace_path, params: { workspace: { week_start: 1 } }
      assert_response :not_found
      sign_out
    end
    assert_equal 0, Workspace.current.week_start
  end

  test "each setting saves from the Workspace screen and comes back to it" do
    sign_in_as members(:owner)
    patch workspace_path, params: { workspace: { week_start: 1 } }
    assert_redirected_to workspace_path
    assert_equal "Weeks now start on Monday.", flash[:notice]

    patch workspace_path, params: { workspace: { time_zone: "America/New_York" } }
    assert_redirected_to workspace_path
    assert_equal "The workspace's time zone is now America/New_York. Formulas that read today's date are worked out again.", flash[:notice]

    patch workspace_path, params: { workspace: { week_start: 9 } }
    assert_redirected_to workspace_path
    assert_equal "Week start must be a day of the week", flash[:alert]
  end

  test "saved as it changes: the answer carries the sentence the screen shows" do
    sign_in_as members(:owner)
    patch workspace_path, params: { workspace: { week_start: 2 } }, as: :json
    assert_response :success
    assert_equal({ "week_start" => 2, "time_zone" => "Etc/UTC", "notice" => "Weeks now start on Tuesday." }, response.parsed_body)

    patch workspace_path, params: { workspace: { time_zone: "Nowhere/Atall" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Time zone must be a time zone from the list." ], response.parsed_body["errors"]
  end

  test "the sample workspace is added and removed from the Workspace screen" do
    Page.where(parent_id: nil).find_each { it.destroy_for_good(by: nil) }
    sign_in_as members(:owner)
    get workspace_path
    assert_select "form[action=?][method=post] button", demo_path, "Add the sample workspace"
    assert_select "a[href=?]", demo_path, count: 0

    post demo_path
    get workspace_path
    assert_select "a[href=?]", demo_path, text: "Remove the sample workspace…"
    assert_select "form[action=?] button", demo_path, count: 0
  end

  test "Members keeps people, invites and roles only" do
    Demo.new(members(:owner)).build
    sign_in_as members(:owner)
    get members_path
    assert_response :success
    assert_select "select[name='workspace[week_start]'], select[name='workspace[time_zone]']", 0
    assert_select "form[action=?]", workspace_path, 0
    assert_select "a[href=?]", demo_path, 0
    assert_select "#workspace-heading", 0
    assert_select "h2", "Invite someone"
  end
end
