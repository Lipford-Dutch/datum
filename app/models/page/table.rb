# Tables and rows are kinds of page. A table's children are its rows and
# nothing else; a row's parent is always a table and a row holds no pages
# (its body is where its notes go). A table has fields; the first is its
# primary field, whose value is each row's title.
module Page::Table
  extend ActiveSupport::Concern

  PRIMARY_FIELD_NAME = "Name"

  included do
    has_many :fields, -> { ordered }, foreign_key: :table_id, inverse_of: :table, dependent: :delete_all

    scope :rows, -> { where(kind: "row") }
    scope :not_rows, -> { where.not(kind: "row") }
  end

  class_methods do
    # Adds a table with its primary field. The caller has already asked
    # Access whether the member may add a page under parent.
    def add_table(created_by:, parent: nil, title: "")
      transaction do
        table = add(created_by: created_by, parent: parent, title: title, kind: "table")
        table.fields.create!(name: PRIMARY_FIELD_NAME, type: "text", primary: true, position: 0)
        table
      end
    end
  end

  def page? = kind == "page"
  def table? = kind == "table"
  def row? = kind == "row"

  # The table a row belongs to.
  def table = (parent if row?)

  def primary_field = fields.find(&:primary?)

  # The table's rows outside the trash, by parent_id alone: the caller has
  # decided access once, for the table.
  def live_rows = Page.rows.untrashed.where(parent_id: id)

  private
    # A row sits in a table; a page or table sits at the top level or in a page.
    def parent_fits_kind
      return unless new_record? || will_save_change_to_parent_id?

      if row?
        errors.add(:base, "A row belongs to a table") unless parent&.table?
      elsif parent && !parent.page?
        errors.add(:base, parent.table? ? "Pages cannot be added inside a table" : "Pages cannot be added inside a row")
      end
    end
end
