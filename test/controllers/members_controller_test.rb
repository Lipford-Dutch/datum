require "test_helper"

class MembersControllerTest < ActionDispatch::IntegrationTest
  test "an owner sees members and pending invites" do
    invite = Invite.create!(role: "viewer", created_by: members(:owner))
    Invite.create!(role: "editor", created_by: members(:owner)).revoke

    sign_in_as members(:owner)
    get members_path

    assert_response :success
    assert_select "#" + ActionView::RecordIdentifier.dom_id(members(:former)), /deactivated/
    assert_select ".list__item", text: /Invite as viewer/, count: 1
    assert_select "form[action='#{members_invite_path(invite)}']"
  end

  test "an editor and a viewer get 404 on the members page and every action under it" do
    target = members(:viewer)
    invite = Invite.create!(role: "viewer", created_by: members(:owner))
    requests = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next unless path.start_with?("/members")

      [ route.verb.downcase, path.sub(":member_id", target.id.to_s).sub(":id", invite.id.to_s) ]
    end
    assert_operator requests.size, :>=, 7

    %i[editor viewer].each do |role|
      sign_in_as members(role)
      requests.each do |verb, path|
        send(verb, path, params: { member: { role: "owner" }, invite: { role: "owner" } })
        assert_response :not_found, "#{role} #{verb.upcase} #{path}"
      end
      sign_out
    end

    assert target.reload.viewer? && !target.editor?, "nothing changed"
    assert invite.reload.usable?
    assert_equal 1, Invite.count
    assert_empty PasswordReset.all
  end

  test "an owner changes a role" do
    sign_in_as members(:owner)
    patch member_path(members(:viewer)), params: { member: { role: "editor" } }

    assert_redirected_to members_path
    assert members(:viewer).reload.editor?
  end

  test "the last active owner cannot be demoted or deactivated" do
    sign_in_as members(:owner)

    patch member_path(members(:owner)), params: { member: { role: "editor" } }
    assert_equal "The workspace needs at least one active owner", flash[:alert]
    post member_deactivation_path(members(:owner))
    assert_equal "The workspace needs at least one active owner", flash[:alert]

    assert members(:owner).reload.owner?
  end

  test "an owner deactivates and reactivates a member" do
    sign_in_as members(:owner)

    post member_deactivation_path(members(:editor))
    assert_redirected_to members_path
    assert_not members(:editor).reload.active?

    delete member_deactivation_path(members(:editor))
    assert members(:editor).reload.active?
  end

  test "an owner makes a reset link that is shown once" do
    sign_in_as members(:owner)
    post member_reset_link_path(members(:editor))
    follow_redirect!

    link = css_select(".link-box input").first["value"]
    token = Rack::Utils.parse_query(URI(link).query).fetch("token")
    assert_equal "/reset", URI(link).path
    assert_equal members(:editor), PasswordReset.find_by_token(token).member

    get members_path
    assert_select ".link-box", false, "the link is not shown again"
  end

  test "no reset link for a deactivated member" do
    sign_in_as members(:owner)
    post member_reset_link_path(members(:former))
    assert_match(/Reactivate/, flash[:alert])
    assert_empty PasswordReset.all
  end

  test "an owner removes a member for good, after a confirmation that says so (#54)" do
    Comments::Write.new(members(:editor)).create(pages(:handbook), "<p>Read me</p>")
    sign_in_as members(:owner)
    get members_path
    confirm = css_select("form[action='#{member_removal_path(members(:editor))}']").first["data-turbo-confirm"]
    assert_match "for good? This cannot be undone", confirm
    assert_select "form[action='#{member_removal_path(members(:owner))}']", 0, "never oneself"

    post member_removal_path(members(:editor))
    assert_redirected_to members_path
    assert_equal "Eddie Editor is removed. Their email can be invited again, as a new member.", flash[:notice]
    assert members(:editor).reload.removed?

    get members_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(members(:editor))}", 0, "removed members leave the list"
    post member_removal_path(members(:editor))
    assert_response :not_found
    delete member_deactivation_path(members(:editor))
    assert_response :not_found, "no coming back"

    get page_activity_path(pages(:handbook))
    assert_match "Eddie Editor", response.body, "what they wrote keeps their name"

    post member_removal_path(members(:owner))
    assert_redirected_to members_path
    assert_equal "You cannot remove yourself", flash[:alert]
  end

  test "making a member a viewer deactivates their agents and says so (#54)" do
    create_agent(members(:editor), role: "editor", name: "Sync bot")
    create_agent(members(:editor), role: "viewer", name: "Read bot")
    sign_in_as members(:owner)
    patch member_path(members(:editor)), params: { member: { role: "viewer" } }
    assert_equal "Eddie Editor now has the role viewer. Their 2 agents are deactivated and their tokens revoked: viewers cannot have agents.", flash[:notice]
    assert_empty members(:editor).agents.active
  end
end
