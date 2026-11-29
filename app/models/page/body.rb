# Saving a page's body. Each save names the body_version it started from; a
# save from an older copy is refused (Stale), so two members editing one page
# never overwrite each other without being told. A body over MAXIMUM_BYTES of
# HTML is refused with a sentence.
module Page::Body
  extend ActiveSupport::Concern

  MAXIMUM_BYTES = 2.megabytes

  # Raised when the body changed since the version the save started from.
  class Stale < StandardError
    attr_reader :current_version

    def initialize(current_version)
      @current_version = current_version
      super("Someone else changed this page while you were writing")
    end
  end

  included do
    validate :body_within_limit
  end

  # Saves html as the body if the stored body is still at version. Returns
  # true, or false with errors (too large); raises Stale. The check reads
  # uncached inside the IMMEDIATE transaction, so of two saves from the same
  # version only the first gets through.
  def update_body(html, version:)
    # Refuse an oversized body before parsing it; the validation covers other writers.
    if html.to_s.bytesize > MAXIMUM_BYTES
      errors.add(:base, too_long_message)
      return false
    end

    transaction do
      current = self.class.uncached { self.class.where(id: id).pick(:body_version) }
      raise Stale.new(current) unless version.to_s == current.to_s

      self.body = html
      self.body_version = current + 1
      save
    end
  end

  private
    def body_within_limit
      return unless rich_text_body&.changed?
      return unless rich_text_body.body.to_html.bytesize > MAXIMUM_BYTES

      errors.add(:base, too_long_message)
    end

    def too_long_message
      "The page is too long to save: over #{MAXIMUM_BYTES / 1.megabyte} MB. Split it into more pages."
    end
end
