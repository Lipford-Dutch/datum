require "test_helper"

class InviteTest < ActiveSupport::TestCase
  DETAILS = { name: "Nina New", email: "nina@example.com", password: "correct horse battery",
              password_confirmation: "correct horse battery" }.freeze

  setup { @invite = Invite.create!(role: "editor", created_by: members(:owner)) }

  test "the database holds a digest, never the token" do
    assert @invite.token.length >= 40
    stored = Invite.connection.select_rows("SELECT * FROM invites WHERE id = #{@invite.id}").flatten.map(&:to_s)
    assert_not stored.any? { it.include?(@invite.token) }
    assert_equal @invite, Invite.find_by_token(@invite.token)
    assert_nil Invite.find(@invite.id).token, "a loaded invite cannot give its token back"
    assert_nil Invite.find_by_token(Invite.find(@invite.id).token_digest), "the digest is not a token"
  end

  test "accept creates a member with the invite's role, once" do
    member = Invite.find_by_token(@invite.token).accept(**DETAILS)
    assert member.persisted?
    assert member.editor?
    assert_equal member, @invite.reload.member
    assert_not @invite.usable?

    assert_raises(OneTimeLink::Unusable) { @invite.accept(**DETAILS, email: "again@example.com") }
  end

  test "invalid details leave the invite usable" do
    member = @invite.accept(**DETAILS, password: "short", password_confirmation: "short")
    assert_not member.persisted?
    assert member.errors.of_kind?(:password, :too_short)
    assert @invite.reload.usable?
  end

  test "an email already used by a member is refused and the invite still works" do
    member = @invite.accept(**DETAILS, email: "Eddie@example.com")
    assert_not member.persisted?
    assert @invite.reload.usable?
  end

  test "an invite expires after 7 days" do
    travel 7.days - 1.minute
    assert @invite.reload.usable?
    travel 2.minutes
    assert_not @invite.reload.usable?
    assert_raises(OneTimeLink::Unusable) { @invite.accept(**DETAILS) }
  end

  test "a revoked invite cannot be accepted" do
    @invite.revoke
    assert_not @invite.usable?
    assert_not_includes Invite.pending, @invite
    assert_raises(OneTimeLink::Unusable) { @invite.accept(**DETAILS) }
  end
end
