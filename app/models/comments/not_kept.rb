# What an old comment holds that its editor does not take, so that saving an
# edit removes it: anything but words and mentions. The form says so as it
# opens (#282). What kind of thing a tag names is read from its signed id
# alone, so the sentence is the same whether the thing is there or not.
module Comments::NotKept
  KINDS = { "ActiveStorage::Blob" => "file", "View" => "embedded view" }.freeze

  module_function

  # What is there and what saving does, or nil when all of it is kept. It is
  # about the text as stored, also in the form of a refused edit. A comment of
  # nothing else opens empty, and an empty one is not saved.
  def sentence(comment)
    html = comment.body&.body_in_database&.to_html
    kinds = kinds(html)
    return if kinds.empty?

    named = KINDS.values.filter_map { |kind| { 0 => nil, 1 => "#{kind == "file" ? "a" : "an"} #{kind}" }.fetch(kinds.count(kind), kind.pluralize) }
    named << (named.any? ? "something else" : "something") if kinds.include?(nil)
    them = named.many? || kinds.compact.many? ? "them" : "it"
    alone = Comments::Write.blank?(ActionText::Content.new(AttachmentTags.mentions_only(html)))
    "This comment has #{named.to_sentence} that cannot be kept when you edit it here. " +
      (alone ? "Write something to save without #{them}, or cancel to keep #{them}." : "Saving removes #{them}.")
  end

  # The kind of each thing not kept; nil for one of another kind.
  def kinds(html)
    # The tags as the editor gets them, by its own rule: their type decides.
    tags = ActionText::Fragment.wrap(AttachmentTags.rewrite(html)).find_all(ActionText::Attachment.tag_name)
    tags.reject { it["content-type"] == Mentions::CONTENT_TYPE }.map { KINDS[AttachmentTags.named(it["sgid"])&.first] } +
      ActionText::Fragment.wrap(html.to_s).find_all(OutsideMedia::MEDIA).map { nil }
  end
end
