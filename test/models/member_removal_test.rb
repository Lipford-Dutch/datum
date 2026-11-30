require "test_helper"

# Removing a member for good (#54): a tombstone that keeps the name for the
# history and holds nothing else: no email, password, sessions, access,
# list places, agents or tokens.
class MemberRemovalTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @eddie = members(:editor)
    @jobs = create_jobs_table(@eddie)
  end

  test "a removed member keeps their name on what they did, and holds nothing else" do
    @eddie.sessions.create!(ip_address: "1.2.3.4")
    reset = PasswordReset.create!(member: @eddie, created_by: members(:owner))
    agent, token = create_agent(@eddie, role: "editor", name: "Sync bot")
    shared = Page.add(created_by: members(:owner), title: "Plans for two")
    Sharing.new(members(:owner), shared).restrict
    Sharing.new(members(:owner), shared).add(@eddie, "edit")
    Sharing.new(members(:owner), shared).add(agent, "view")
    comment = Comments::Write.new(@eddie).create(@jobs.roof, "<p>On it</p>").comment
    person = add_field(@jobs.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { person.key => @eddie.id })

    assert @eddie.remove(by: members(:owner)), @eddie.errors.full_messages.to_sentence
    @eddie.reload

    assert @eddie.removed?
    assert_not @eddie.active?
    assert_nil @eddie.email
    assert_nil @eddie.password_digest
    assert_equal "Eddie Editor", @eddie.name, "the tombstone keeps the name"
    assert_nil Member.sign_in(email: "eddie@example.com", password: "correct horse battery")
    assert_empty @eddie.sessions
    assert_not reset.reload.usable?
    assert agent.reload.removed?
    assert_not agent.active?
    assert token.then { Token.find_by(token_digest: Token.digest(it)) }.revoked_at
    assert_nil Token.authenticate(token)
    assert_empty Share.where(member_id: [ @eddie.id, agent.id ]), "off every page's list"

    assert_equal "Eddie Editor", comment.reload.member.name
    assert_equal @eddie, @jobs.roof.reload.created_by
    assert_equal "Eddie Editor", Change.where(member_id: @eddie.id).first.member.label
    assert_equal "Eddie Editor (removed)", person.value_type.format(@jobs.roof.reload.values[person.key])
    assert_not @eddie.reactivate
    assert_not @eddie.change_role("owner")
  end

  test "the email is free: an invite with it makes a new member, not the old one back" do
    @eddie.remove(by: members(:owner))
    invite = Invite.create!(role: "viewer", created_by: members(:owner))
    again = invite.accept(name: "Eddie Again", email: "eddie@example.com", password: "correct horse battery", password_confirmation: "correct horse battery")
    assert again.persisted?, again.errors.full_messages.to_sentence
    assert_not_equal @eddie.id, again.id
    assert again.viewer?
    assert_not again.editor?
    assert_equal again, Member.sign_in(email: "eddie@example.com", password: "correct horse battery")
  end

  test "an owner cannot remove themself or the last active owner; invites a removed owner made are void" do
    owner = members(:owner)
    assert_not owner.remove(by: owner)
    assert_equal [ "You cannot remove yourself" ], owner.errors.full_messages
    assert_not owner.remove(by: @eddie)
    assert_equal [ "The workspace needs at least one active owner" ], owner.reload.errors.full_messages
    assert_not owner.reload.removed?
    assert owner.active?

    other = Member.create!(name: "Otto", email: "otto@example.com", password: "correct horse battery", role: "owner")
    invite = Invite.create!(role: "editor", created_by: other)
    assert other.remove(by: owner)
    assert_not invite.reload.usable?
  end

  test "a removed member does not break search or the workspace export" do
    Comments::Write.new(@eddie).create(@jobs.roof, "<p>Roof is done</p>")
    @eddie.remove(by: members(:owner))

    assert_equal 1, Search.new(members(:owner)).find("roof").rows.total
    export = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    assert_equal "done", export.reload.state
    export.remove_file
  end
end
