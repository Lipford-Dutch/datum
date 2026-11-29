# Comments with mentions, written the way Lexxy writes them.
module ActivityTestHelper
  def mention(member)
    %(<action-text-attachment sgid="#{member.attachable_sgid}" content-type="#{Mentions::CONTENT_TYPE}"></action-text-attachment>)
  end

  def comment!(member, page, html = "<p>A comment</p>")
    result = Comments::Write.new(member).create(page, html)
    assert result.ok?, result.problems.to_sentence
    result.comment
  end
end

ActiveSupport.on_load(:active_support_test_case) { include ActivityTestHelper }
