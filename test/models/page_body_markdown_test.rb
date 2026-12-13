require "test_helper"

class PageBodyMarkdownTest < ActiveSupport::TestCase
  test "underscores in a link's address are left alone, while the label and the text around it take emphasis" do
    html = Page::Body::Markdown.to_html("See [the _docs_](https://example.com/foo_bar_baz) and _this_")
    assert_includes html, %(<a href="https://example.com/foo_bar_baz">the <em>docs</em></a>)
    assert_includes html, "<em>this</em>"
    assert_includes Page::Body::Markdown.to_html("[x](https://example.com/a__b__c)"), %(href="https://example.com/a__b__c")
    assert_includes Page::Body::Markdown.to_html("[x](https://example.com/a*b*c)"), %(href="https://example.com/a*b*c")
  end
end
