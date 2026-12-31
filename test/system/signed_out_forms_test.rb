require "application_system_test_case"

# Who comes back to a form for signing in, setting up, joining or a new
# password finds it empty (signed_out.js).
class SignedOutFormsTest < ApplicationSystemTestCase
  FORMS = { "sign-in" => 2, "first setup" => 4, "joining" => 4, "a new password" => 2 }

  FORMS.each do |form, count|
    # A page that opened a window (Chrome) or listens for unload (Firefox) is not
    # kept in memory, so it is loaded anew.
    { "the page as it was left" => "", "the page loaded anew" => "open('/up'); addEventListener('unload', () => {})" }.each do |how, script|
      test "#{form} is empty on Back: #{how}" do
        visit address(form)
        kept = tokens
        assert_equal count, fields.size
        fields.each { it.set(it["type"] == "email" ? "somebody@example.com" : "words typed here") }
        assert_equal count, fields.count { it.value.present? }
        page.execute_script("window.earlier = true; #{script}")
        come_back
        assert_nil page.evaluate_script("window.earlier"), "loaded anew" if script.present?
        assert_equal [ "" ] * count, fields.map(&:value)
        assert_equal kept, tokens
        assert_empty fields.map { it["autocomplete"] } - %w[ name username current-password new-password ]
        fields.first.set("typed after") # what is typed from then on stays
        assert_equal "typed after", fields.first.value
      end
    end
  end

  test "joining is empty on Forward" do
    visit "/up"
    visit address("joining")
    kept = tokens
    fields.each { it.set(it["type"] == "email" ? "somebody@example.com" : "words typed here") }
    assert_equal 4, fields.count { it.value.present? }
    here = page.current_url
    page.execute_script("setTimeout(() => history.back())")
    assert_current_path "/up"
    page.execute_script("setTimeout(() => history.forward())")
    come_to here
    assert_equal [ "" ] * 4, fields.map(&:value)
    assert_equal kept, tokens
  end

  teardown { (page.windows - [ page.current_window ]).each(&:close) }

  private
    def fields = all("main form input:not([type=hidden]):not([type=submit])")
    def tokens = all("main form input[name=token]", visible: :all, wait: 0).map(&:value)

    def address(form)
      case form
      when "sign-in" then new_session_path
      when "joining" then join_path(token: Invite.create!(role: "editor", created_by: members(:owner)).token)
      when "a new password" then password_reset_path(token: PasswordReset.create!(member: members(:editor), created_by: members(:owner)).token)
      when "first setup"
        ActiveRecord::Base.connection.execute("PRAGMA defer_foreign_keys = ON")
        Member.delete_all
        setup_path
      end
    end

    # Leaves by a full load, as by a bookmark, and goes Back.
    def come_back
      here = page.current_url
      page.execute_script("setTimeout(() => { location.href = '/up' })")
      assert_current_path "/up"
      page.execute_script("setTimeout(() => history.back())")
      come_to here
    end

    def come_to(address)
      assert_current_path address, url: true
      assert_selector "main form"
      sleep 1 # a browser puts values back by the end of the load
    end
end
