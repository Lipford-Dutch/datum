# A titled node in the workspace tree, with a rich text body and, optionally,
# child pages. Tables and rows are kinds of page (Page::Table), so nothing
# here assumes the kind is "page".
class Page < ApplicationRecord
  KINDS = %w[page table row].freeze
  TITLE_MAXIMUM = 255
  BRANCH_SIZE = 200 # children shown at once in a sidebar branch or the move dialog

  include Tree, Trash, Body, Broadcasts, Table, Row

  belongs_to :parent, class_name: "Page", optional: true
  belongs_to :created_by, class_name: "Member", optional: true # a row sent through a public form has none
  has_many :children, -> { ordered }, class_name: "Page", foreign_key: :parent_id, inverse_of: :parent
  has_rich_text :body
  # M10: removed before the change log, since notifications point at changes.
  has_many :notifications, dependent: :delete_all
  has_many :comments, -> { thread }, dependent: :destroy
  has_many :change_log, class_name: "Change", dependent: :delete_all
  has_many :shares, dependent: :delete_all

  # A page is a page, a table or a row for good: what it holds depends on it.
  attr_readonly :kind

  normalizes :title, with: -> { it.strip }

  # M13: a page's or table's title is searched; a row's goes through Rows::Write.
  after_save -> { Search::Index.pages([ self ]) }, if: -> { !row? && saved_change_to_title? }

  validates :kind, inclusion: { in: KINDS }
  validates :created_by, presence: true, unless: :row?
  validates :title, length: { maximum: TITLE_MAXIMUM }
  validate :parent_fits_kind

  scope :ordered, -> { order(:position, :id) }
  scope :roots, -> { where(parent_id: nil) }
  scope :recently_edited, -> { order(updated_at: :desc, id: :desc) }

  # What to call a page whose title is blank.
  def name = title.presence || "Untitled"
end
