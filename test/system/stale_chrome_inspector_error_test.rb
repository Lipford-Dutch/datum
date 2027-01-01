require "application_system_test_case"

class StaleChromeInspectorErrorTest < ActiveSupport::TestCase
  DETACHED = 'unknown error: unhandled inspector error: {"code":-32000,"message":"Node with given id does not belong to the document"}'

  { visible?: :element_displayed?, text: :element_text }.each do |reader, command|
    test "#{reader} retries Chrome's stale-node inspector UnknownError" do
      page = page_with_error(command, "unknown error", DETACHED)
      element = page.find("div", visible: :all)
      assert_equal(reader == :text ? "Hello" : true, element.public_send(reader))
      assert_equal 2, @calls
    end

    %i[find assert_selector].each do |query|
      test "#{query} retries Chrome's stale-node inspector UnknownError while checking #{reader}" do
        page = page_with_error(command, "unknown error", DETACHED)
        filters = reader == :text ? { text: "Hello" } : { visible: true }
        assert page.public_send(query, "div", **filters)
        assert_operator @calls, :>=, 2
      end
    end
  end

  test "leaves unrelated UnknownErrors unchanged and does not retry them" do
    page = page_with_error(:element_text, "unknown error", "unknown error: something else went wrong")
    error = assert_raises(Selenium::WebDriver::Error::UnknownError) { page.find("div").text }
    assert_includes error.message, "something else went wrong"
    assert_equal 1, @calls
  end

  test "continues retrying real StaleElementReferenceError" do
    page = page_with_error(:element_text, "stale element reference", "stale element reference: stale element not found")
    assert_equal "Hello", page.find("div").text
    assert_equal 2, @calls
  end

  test "preserves message, backtrace, and remote stacktrace cause on converted Response error" do
    stacktrace = [
      { "className" => "Inspector", "fileName" => "inspector.cc", "lineNumber" => 42, "methodName" => "getText" }
    ]
    original = nil
    response_class = Class.new(Selenium::WebDriver::Remote::Response) do
      define_method(:error) do
        original = Selenium::WebDriver::Remote::Response.instance_method(:error).super_method.bind_call(self)
      end
    end
    response_class.prepend(StaleChromeInspectorError)

    error = assert_raises(Selenium::WebDriver::Error::StaleElementReferenceError) do
      response_class.new(
        500,
        "value" => { "error" => "unknown error", "message" => DETACHED, "stacktrace" => stacktrace }
      )
    end

    assert_instance_of Selenium::WebDriver::Error::UnknownError, original
    assert_equal original.message, error.message
    assert_operator error.message.scan(Selenium::WebDriver::Error::SUPPORT_MSG).length, :<=, 1
    assert_equal original.backtrace, error.backtrace
    assert_same original.cause, error.cause
    assert_equal [ "[remote server] Inspector(inspector.cc):42:in `getText'" ], error.cause.backtrace
  end

  private
    # Exercise Capybara's synchronization loop and Selenium's response parser without starting Chrome.
    def page_with_error(command, error_code, message)
      page = Capybara::Session.new(:selenium)
      bridge = Object.new
      @calls = 0
      answer = lambda do
        @calls += 1
        if @calls == 1
          Selenium::WebDriver::Remote::Response.new(500, "value" => { "error" => error_code, "message" => message })
        end
        command == :element_text ? "Hello" : true
      end
      bridge.define_singleton_method(:element_displayed?) { |_| true } if command == :element_text
      bridge.define_singleton_method(command) { |_| answer.call }
      native = Selenium::WebDriver::Element.new(bridge, "node")
      node = Capybara::Selenium::Node.new(page.driver, native)
      page.driver.define_singleton_method(:find_css) { |*| [ node ] }
      page
    end
end
