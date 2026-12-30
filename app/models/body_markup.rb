# What a stored text (a page's body, a comment) may carry besides its words:
# a short list of attributes, and nothing that loads or runs by itself. A
# picture, a video or a file is only ever an attachment tag, whose address
# datum writes (AttachmentTags); so no stored text holds an address for a
# browser to fetch that datum did not make. A link's href stays: it is where
# a person may go, and nothing asks for it before they do.
#
# Used on every save (Page::Body::Attachments, Comments::Write) and when a
# text fills the editor. What was stored before is read through OutsideMedia.
module BodyMarkup
  ATTACHMENT = %w[ sgid content-type url filename filesize width height previewable presentation caption alt ].freeze
  LINK = %w[ href title class target rel ].freeze
  OTHER = %w[ class title style dir lang start value colspan rowspan data-language data-highlight-language ].freeze
  NEVER = "img, picture, video, audio, source, track, embed, object, iframe, frame, svg, math, style, link, meta, base, script, input, template".freeze
  # The one kind of value that could name something to fetch: url(), image-set(), or one written with escapes.
  FETCHES = /url|image|\\/i

  module_function

  # fragment (Nokogiri), changed in place, with only what may be stored.
  def clean(fragment)
    fragment.css(NEVER).each(&:remove)
    fragment.css("*").each do |node|
      kept = kept_on(node)
      node.attribute_nodes.each { it.unlink unless it.node_name.in?(kept) }
      node.remove_attribute("style") if node["style"]&.match?(FETCHES)
    end
    fragment
  end

  def kept_on(node)
    case node.name
    when ActionText::Attachment.tag_name then ATTACHMENT
    when "a" then LINK
    else OTHER
    end
  end
end
