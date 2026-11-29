require "test_helper"

class MemberTest < ActiveSupport::TestCase
  PASSWORD = "correct horse battery"

  test "email is unique whatever its case, and stored lowercase" do
    member = Member.create!(name: "Sam", email: "  Sam@Example.COM ", password: PASSWORD, role: "editor")
    assert_equal "sam@example.com", member.email

    duplicate = Member.new(name: "Other", email: "SAM@example.com", password: PASSWORD, role: "viewer")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:email], "is already used by a member"
  end

  test "a password needs at least 12 characters" do
    member = Member.new(name: "Sam", email: "sam@example.com", password: "elevenchars", role: "editor")
    assert_not member.valid?
    assert member.errors.of_kind?(:password, :too_short)

    member.password = "twelve chars"
    assert member.valid?
  end

  test "the role must be one of owner, editor and viewer, and the kind a person" do
    member = members(:editor)
    member.role = "admin"
    assert_not member.valid?

    member.role = "viewer"
    member.kind = "robot"
    assert_not member.valid?
  end

  test "role predicates: each role can do what the ones below it can" do
    assert_equal [ true, true, true ], predicates(members(:owner))
    assert_equal [ false, true, true ], predicates(members(:editor))
    assert_equal [ false, false, true ], predicates(members(:viewer))
    assert_equal [ false, false, false ], predicates(members(:former)), "a deactivated member can do nothing"
  end

  test "sign_in answers nil alike for a wrong email, a wrong password and a deactivated member" do
    assert_equal members(:editor), Member.sign_in(email: "EDDIE@example.com", password: PASSWORD)
    assert_nil Member.sign_in(email: "nobody@example.com", password: PASSWORD)
    assert_nil Member.sign_in(email: "eddie@example.com", password: "wrong password!")
    assert_nil Member.sign_in(email: "fran@example.com", password: PASSWORD)
    assert_nil Member.sign_in(email: nil, password: nil)
  end

  test "set_up_owner creates the first owner and refuses once any member exists" do
    assert_raises(Member::AlreadySetUp) { Member.set_up_owner(name: "Ann", email: "ann@example.com", password: PASSWORD) }

    [ Page, Member ].each(&:delete_all)
    owner = Member.set_up_owner(name: "Ann", email: "ann@example.com", password: PASSWORD, role: "viewer")
    assert owner.persisted?
    assert owner.owner?, "set_up_owner always makes an owner"
  end

  test "the last active owner cannot be demoted or deactivated" do
    owner = members(:owner)
    assert_not owner.change_role("editor")
    assert_includes owner.errors[:base], "The workspace needs at least one active owner"
    assert_not owner.reload.deactivate
    assert owner.reload.owner?
  end

  test "with a second active owner, one owner can be demoted" do
    members(:editor).change_role("owner")
    assert members(:owner).change_role("viewer")
  end

  test "a deactivated owner does not count as the other owner" do
    members(:former).update_columns(role: "owner")
    assert_not members(:owner).change_role("editor")
  end

  test "deactivating ends every session and keeps the record; reactivating allows sign-in again" do
    member = members(:editor)
    member.sessions.create!
    member.sessions.create!

    assert member.deactivate
    assert_empty member.sessions.reload
    assert Member.exists?(member.id)
    assert_nil Member.sign_in(email: member.email, password: PASSWORD)

    assert member.reactivate
    assert_equal member, Member.sign_in(email: member.email, password: PASSWORD)
  end

  test "change_password needs the current password and ends every other session" do
    member = members(:editor)
    kept = member.sessions.create!
    other = member.sessions.create!

    assert_not member.change_password(current_password: "wrong password!", password: "a new password here",
      password_confirmation: "a new password here", keeping: kept)
    assert Session.exists?(other.id), "a refused change ends nothing"

    member.reload
    assert member.change_password(current_password: PASSWORD, password: "a new password here",
      password_confirmation: "a new password here", keeping: kept)
    assert_equal [ kept ], member.sessions.reload
    assert Member.sign_in(email: member.email, password: "a new password here")
  end

  test "change_password refuses a blank or unconfirmed new password" do
    member = members(:editor)
    assert_not member.change_password(current_password: PASSWORD, password: "", password_confirmation: "")
    assert_not member.reload.change_password(current_password: PASSWORD, password: "a new password here",
      password_confirmation: "something else entirely")
    assert Member.sign_in(email: member.email, password: PASSWORD)
  end

  private
    def predicates(member) = [ member.owner?, member.editor?, member.viewer? ]

  test "deactivating a member closes their open live update connections" do
    member = members(:editor)
    channel = "action_cable/#{member.to_gid_param}"
    server = ActionCable.server
    server.pubsub.clear_messages(channel) if server.pubsub.respond_to?(:clear_messages)

    member.deactivate

    messages = server.pubsub.broadcasts(channel).map { JSON.parse(it) }
    assert_equal [ { "type" => "disconnect", "reconnect" => false } ], messages
  end
end
