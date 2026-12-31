# The attachment tags in a page body or a comment, as datum writes them. What
# a tag says is worked out from the thing its signed id names: a file's
# content type and address, a mention's and an embedded view's content type
# alone. The address is this workspace's own and names no host, so a body
# reads the same when datum moves to another address. A caption, a size and
# the like stay as they were sent.
#
# Used when a body is saved, and when it fills the editor, so one stored
# before this is served the same way.
module AttachmentTags
  module_function

  # html with each tag that names something written so, and nothing else that
  # a stored text may not carry (BodyMarkup).
  def rewrite(html)
    fragment = ActionText::Fragment.wrap(html.to_s)
    fragment.find_all(ActionText::Attachment.tag_name).each { write(it, resolve(it["sgid"])) if it["sgid"].present? }
    BodyMarkup.clean(fragment.source)
    fragment.to_html
  end

  # html with each mention as a tag that names it, and any other attachment as
  # a bare tag: a comment holds no other, whatever the tag names. Each thing
  # named is read once, however often it is there.
  def mentions_only(html)
    fragment = ActionText::Fragment.wrap(html.to_s)
    names, found = {}, {}
    fragment.find_all("#{ActionText::Attachment.tag_name}, #{ActionText::TrixAttachment::SELECTOR}").each do |node|
      # Trix's form of a tag comes first, as in Action Text; one that says
      # nothing makes no attachment.
      trix = trix_attributes(node)
      next if trix == {} && node.name != ActionText::Attachment.tag_name

      sgid = trix == {} ? node["sgid"] : trix&.fetch("sgid", nil)
      name = names.fetch(sgid) { names[sgid] = named(sgid) }
      thing = found.fetch(name) { found[name] = resolve(sgid) } if name
      node.replace(ActionText::HtmlConversion.create_element(ActionText::Attachment.tag_name, thing.is_a?(Member) ? { "sgid" => sgid } : {}))
    end
    fragment.to_html
  end

  # What an attachment in Trix's form says; nil when it is not in pairs of
  # names and values, which Action Text cannot read.
  def trix_attributes(node)
    ActionText::TrixAttachment.new(node).attributes
  rescue NoMethodError, TypeError
    nil
  end

  # A stored rich text to fill an editor with: a copy, never saved.
  def for_editor(rich_text)
    rich_text && ActionText::RichText.new(body: rewrite(rich_text.body&.to_html))
  end

  # What a signed id names, or nil: not ours, or deleted since.
  def resolve(sgid)
    return if sgid.blank?

    GlobalID::Locator.locate_signed(sgid.to_s, for: ActionText::Attachable::LOCATOR_NAME)
  rescue ActiveRecord::RecordNotFound
    nil
  end

  # The kind and id a signed id names, there or deleted since; nil for one not
  # signed here.
  def named(sgid)
    named = SignedGlobalID.parse(sgid.to_s, for: ActionText::Attachable::LOCATOR_NAME)
    [ named.model_name, named.model_id ] if named
  end

  def write(node, found)
    node.remove_attribute("content")
    if found.is_a?(ActiveStorage::Blob)
      node["content-type"] = found.content_type.to_s
      node["url"] = address(found, preview: node["previewable"].present?)
    else
      node["content-type"] = found.attachable_content_type if found
      node.remove_attribute("url")
    end
  end

  # Where a file is, or the picture of its first page, when the tag shows one.
  def address(blob, preview: false)
    urls = Rails.application.routes.url_helpers
    return urls.rails_blob_path(blob, only_path: true) unless preview && blob.previewable?

    urls.rails_representation_path(blob.preview(resize_to_limit: ActiveStorage::BlobWithPreviewUrl::PREVIEW_SIZE), only_path: true)
  end
end
