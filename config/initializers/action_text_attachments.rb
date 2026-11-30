# An attachment's content type: its tag's, or else what it refers to says
# (a View or a Member answer attachable_content_type, not content_type).
# Lexxy asks for it when it draws a stored attachment in the editor, so a
# tag saved without one (from before bodies were normalised, M8) never
# makes the page fail to open. Page::Body::Attachments stores it on every tag.
module AttachmentContentType
  def content_type
    node["content-type"].presence || attachable.try(:content_type) || attachable.try(:attachable_content_type) || "application/octet-stream"
  end
end

Rails.application.config.to_prepare do
  ActionText::Attachment.prepend(AttachmentContentType) unless ActionText::Attachment < AttachmentContentType
end
