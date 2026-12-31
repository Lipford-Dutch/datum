require "application_system_test_case"

# The rule builder (M12) in a browser: the parts follow the trigger and the
# action chosen, a field offers only its type's operators, and a rule built
# in plain words can be tried on a row at once.
class RulesTest < ApplicationSystemTestCase
  test "an editor builds 'When Status becomes Done, notify Olive Owner' and runs it on a row" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    click_on "Rules"
    assert_heading :h1, "Rules"
    assert_text "No rules on Jobs yet."
    assert_presses_work

    select "Status", from: "The field"
    operators = find_field("Changes how").all("option").map(&:text)
    assert_includes operators, "becomes any of"
    assert_not_includes operators, "becomes more than", "a select field offers only its own operators"
    select "becomes", from: "Changes how"
    fill_in "To the value", with: "Done"

    assert_field "The field to set", visible: true
    select "notify a member", from: "Then"
    assert_no_field "The field to set" # the set-a-field part is hidden
    select "Olive Owner", from: "Who to notify"
    fill_in "Message", with: "{Name} is done"
    click_on "Add rule"

    assert_heading :h1, "When Status becomes Done, notify Olive Owner"
    assert_text "The rule is on."
    fill_in "Row", with: "Roof"
    click_on "Run now"
    assert_message "Ran on Roof: Notified Olive Owner."
    assert_selector ".rule-run--ran", text: "Roof"
    assert_equal "Roof is done", Notification.where(member: members(:owner), kind: "rule").sole.message
    assert_no_sideways_scroll
  end
end
