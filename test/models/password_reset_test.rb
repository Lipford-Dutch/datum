require "test_helper"

class PasswordResetTest < ActiveSupport::TestCase
  NEW_PASSWORD = "a brand new password"

  setup do
    @member = members(:editor)
    @reset = @member.password_resets.create!(created_by: members(:owner))
  end

  test "redeem sets the password once and ends every session" do
    @member.sessions.create!
    assert PasswordReset.find_by_token(@reset.token).redeem(password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD)
    assert_empty @member.sessions.reload
    assert_equal @member, Member.sign_in(email: @member.email, password: NEW_PASSWORD)

    assert_raises(OneTimeLink::Unusable) { @reset.reload.redeem(password: "another password!", password_confirmation: "another password!") }
  end

  test "a refused password leaves the link usable" do
    assert_not @reset.redeem(password: "short", password_confirmation: "short")
    assert @reset.reload.usable?
  end

  test "a reset link expires after 24 hours" do
    travel 24.hours + 1.minute
    assert_not @reset.reload.usable?
    assert_raises(OneTimeLink::Unusable) { @reset.redeem(password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD) }
  end

  test "a new link replaces the earlier one" do
    @member.password_resets.create!(created_by: members(:owner))
    assert_not @reset.reload.usable?
  end

  test "a deactivated member's link does not work" do
    @member.deactivate
    assert_not @reset.reload.usable?
    assert_raises(OneTimeLink::Unusable) { @reset.redeem(password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD) }
  end

  test "a link made before deactivation does not work after reactivation" do
    @member.deactivate
    @member.reactivate
    assert_not @reset.reload.usable?
    assert_raises(OneTimeLink::Unusable) { @reset.redeem(password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD) }
  end

  test "the database holds a digest, never the token" do
    assert_nil PasswordReset.find(@reset.id).token
    assert_not_equal @reset.token, @reset.token_digest
    assert_equal @reset, PasswordReset.find_by_token(@reset.token)
  end
end
