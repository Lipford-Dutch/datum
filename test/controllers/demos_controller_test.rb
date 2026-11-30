require "test_helper"

# M15: a fresh workspace's home page offers an owner the sample workspace;
# it is added and removed in one step each, by owners only.
class DemosControllerTest < ActionDispatch::IntegrationTest
  setup { Page.where(parent_id: nil).find_each { it.destroy_for_good(by: nil) } }

  test "an owner starts from the sample workspace on a fresh install, and removes it in one step" do
    sign_in_as members(:owner)
    get root_path
    assert_select "button", "Start with a sample workspace"

    post demo_path
    welcome = Demo.welcome
    assert_redirected_to page_path(welcome)
    follow_redirect!
    assert_select "h1, input[value=Welcome]"
    assert_select "button", "Remove the sample workspace"
    assert_select ".embed[aria-label='Jobs, Open jobs']"

    post demo_path
    assert_equal "The sample workspace is already here. Remove it first to build it again.", flash[:alert]

    get members_path
    assert_select "button", "Remove the sample workspace"
    delete demo_path
    assert_redirected_to root_path
    assert_equal "The sample workspace is deleted, with everything in it.", flash[:notice]
    assert_not Page.exists?(welcome.id)
    get root_path
    assert_select "button", "Start with a sample workspace"
  end

  test "an editor is not offered it and cannot add or remove it" do
    sign_in_as members(:editor)
    get root_path
    assert_select "button", text: "Start with a sample workspace", count: 0
    post demo_path
    assert_response :not_found
    assert_not Demo.present?

    Demo.new(members(:owner)).build
    delete demo_path
    assert_response :not_found
    get page_path(Demo.welcome)
    assert_select "button", text: "Remove the sample workspace", count: 0
  end
end
