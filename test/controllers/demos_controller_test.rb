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
    assert_select "a[href=?]", demo_path, text: "Remove the sample workspace…"
    assert_select ".embed[aria-label='Jobs, Open jobs']"

    post demo_path
    assert_equal "The sample workspace is already here. Remove it first to build it again.", flash[:alert]

    get members_path
    assert_select "a[href=?]", demo_path, text: "Remove the sample workspace…"
    get demo_path
    assert_select "p", /What the sample made: Welcome, Customers, Jobs, Tasks, and Materials, with the \d+ rows/
    assert_select "input[type=checkbox]", 0, "nothing of a member's to tick"
    delete demo_path
    assert_redirected_to root_path
    assert_equal "The sample workspace is deleted. What you added is kept, unless you ticked it.", flash[:notice]
    assert_not Page.exists?(welcome.id)
    get root_path
    assert_select "button", "Start with a sample workspace"
  end

  test "the removal screen names what members added, and removes it only when ticked" do
    welcome = Demo.new(members(:owner)).build
    jobs = Page.find_by(title: "Jobs", kind: "table")
    Page.add(created_by: members(:editor), parent: welcome, title: "Our notes")
    Rows::Write.new(members(:editor)).create(jobs, { jobs.primary_field.key => "A job we added" })
    sign_in_as members(:owner)

    get demo_path
    assert_select "p", /Pages members put under the sample's pages move to the top level of the sidebar: Our notes/
    assert_select "label", /Also delete the rows members added to the sample's tables: 1 row in Jobs \(A job we added\)/
    delete demo_path
    assert_redirected_to demo_path
    assert_equal "Tick deleting the 1 row added to the sample's tables, or the sample stays.", flash[:alert]
    assert Demo.present?

    delete demo_path, params: { rows: "1" }
    assert_redirected_to root_path
    assert_not Demo.present?
    assert_nil Page.find_by!(title: "Our notes").parent_id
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
    assert_select "a", text: "Remove the sample workspace…", count: 0
    get demo_path
    assert_response :not_found
  end
end
