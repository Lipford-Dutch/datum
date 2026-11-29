# A comment on a page (a row and a table are pages too): a flat list, oldest
# first, never threaded. The body is rich text whose only attachments are
# mentions of members. A deleted comment keeps its place in the list and
# reads "This comment was deleted". Written only through Comments::Write.
class Comment < ApplicationRecord
  DELETED = "This comment was deleted".freeze

  belongs_to :page
  belongs_to :member
  has_rich_text :body
  has_many :notifications, dependent: :delete_all

  scope :thread, -> { order(:created_at, :id) }
  scope :live, -> { where(deleted_at: nil) }

  def deleted? = deleted_at.present?
  def edited? = edited_at.present?

  # The members this comment mentions, as its body names them now.
  def mentioned = Mentions.in(body)

  # Removes the comments of these pages and their bodies, in a few
  # statements: for a table's rows deleted for good together.
  def self.delete_for_pages(page_ids)
    ids = where(page_id: page_ids).ids
    return if ids.empty?

    ActionText::RichText.where(record_type: name, record_id: ids).delete_all
    where(id: ids).delete_all
  end
end
