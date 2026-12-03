require "test_helper"

# Datum::PublicFormLimit on its own: a body sent in chunks, with no
# Content-Length, is read only up to the limit and refused past it; the app
# behind it never sees the request.
class PublicFormLimitTest < ActiveSupport::TestCase
  setup do
    @reached = false
    @limit = Datum::PublicFormLimit.new(->(env) { @reached = env["rack.input"].read.bytesize; [ 200, {}, [ "ok" ] ] })
  end

  test "a chunked body past the limit is cut off and refused" do
    status, _headers, body = @limit.call(env(StringIO.new("x" * (Forms::Submission::MAXIMUM_REQUEST_BYTES + 1))))
    assert_equal 413, status
    assert_match "This form is too large to send.", body.join
    assert_equal false, @reached
  end

  test "a chunked body within the limit reaches the app whole" do
    status, = @limit.call(env(StringIO.new("x" * 1_000)))
    assert_equal [ 200, 1_000 ], [ status, @reached ]
  end

  test "a Content-Length over the limit is refused without reading anything" do
    input = StringIO.new("never read")
    status, = @limit.call(env(input).merge("CONTENT_LENGTH" => (50.megabytes).to_s))
    assert_equal [ 413, 0 ], [ status, input.pos ]
  end

  test "every other path passes through" do
    status, = @limit.call(env(StringIO.new("x" * 2.megabytes)).merge("PATH_INFO" => "/pages/1/rows", "CONTENT_LENGTH" => 2.megabytes.to_s))
    assert_equal 200, status
  end

  test "the temporary file a chunked body is read into is gone when the request ends, refused or not" do
    files = []
    made = Tempfile.method(:new)
    Tempfile.define_singleton_method(:new) { |*args, **options| made.call(*args, **options).tap { files << it } }
    begin
      @limit.call(env(StringIO.new("x" * 1_000)))
      @limit.call(env(StringIO.new("x" * (Forms::Submission::MAXIMUM_REQUEST_BYTES + 1))))
    ensure
      Tempfile.singleton_class.remove_method(:new)
    end
    assert_equal [ 2, [ nil, nil ] ], [ files.size, files.map(&:path) ], "each was closed and removed, not left for the garbage collector"
  end

  private
    def env(input)
      { "REQUEST_METHOD" => "POST", "PATH_INFO" => "/public/form", "QUERY_STRING" => "token=nothing", "rack.input" => input }
    end
end
