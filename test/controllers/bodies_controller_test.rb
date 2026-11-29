require "test_helper"

class BodiesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:editor) }

  test "the body saves from the version it started with and answers the next version" do
    save_body "<p>First day</p>", version: 0

    assert_response :success
    assert_equal 1, response.parsed_body["version"]
    assert_equal "First day", pages(:handbook).reload.body.to_plain_text
  end

  test "a save from an older version is refused with 409 and the newer body is kept" do
    save_body "<p>Owner's plan</p>", version: 0
    save_body "<p>Editor's stale copy</p>", version: 0

    assert_response :conflict
    assert_equal "Someone else changed this page while you were writing.", response.parsed_body["error"]
    assert_equal 1, response.parsed_body["version"]
    assert_equal "Owner's plan", pages(:handbook).reload.body.to_plain_text
  end

  test "keeping mine saves over the newer body when the member names its version" do
    save_body "<p>Owner's plan</p>", version: 0
    save_body "<p>Editor's text</p>", version: 1

    assert_response :success
    assert_equal "Editor's text", pages(:handbook).reload.body.to_plain_text
  end

  test "a body over 2 MB is refused with a sentence" do
    save_body "<p>#{"x" * (Page::Body::MAXIMUM_BYTES + 1)}</p>", version: 0

    assert_response :unprocessable_entity
    assert_match "over 2 MB", response.parsed_body["error"]
    assert_equal 0, pages(:handbook).reload.body_version
  end

  test "saving into a page that went to the trash answers 404" do
    pages(:handbook).trash
    save_body "<p>Too late</p>", version: 0

    assert_response :not_found
  end

  private
    def save_body(html, version:)
      patch page_body_path(pages(:handbook)), params: { page: { body: html, body_version: version } }, as: :json
    end
end
