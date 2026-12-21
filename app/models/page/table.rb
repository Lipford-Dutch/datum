# Tables and rows are kinds of page. A table's children are its rows and
# nothing else; a row's parent is always a table and a row holds no pages
# (its body is where its notes go). A table has fields; the first is its
# primary field, whose value is each row's title. A table always has at least
# one view; a new one starts with a grid called "All rows".
module Page::Table
  extend ActiveSupport::Concern

  PRIMARY_FIELD_NAME = "Name"

  included do
    has_many :fields, -> { ordered }, foreign_key: :table_id, inverse_of: :table, dependent: :delete_all
    has_many :views, -> { ordered }, foreign_key: :table_id, inverse_of: :table, dependent: :delete_all
    has_many :bulk_tasks, foreign_key: :table_id, inverse_of: :table, dependent: :delete_all

    scope :rows, -> { where(kind: "row") }
    scope :not_rows, -> { where.not(kind: "row") }

    validate :made_the_one_way, on: :create
  end

  class_methods do
    # Adds a table with its primary field. The caller has already asked
    # Access whether the member may add a page under parent.
    def add_table(created_by:, parent: nil, title: "")
      transaction do
        table = place("table", created_by:, parent:, title:) { it.instance_variable_set(:@adding_table, true) }
        table.fields.create!(name: PRIMARY_FIELD_NAME, type: "text", primary: true, position: 0)
        table.views.create!(name: View::DEFAULT_NAME)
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

  # The view a table opens with: its first. A table from before views
  # existed gets its "All rows" here.
  def default_view
    views.first || views.create!(name: View::DEFAULT_NAME)
  end

  # After a field is deleted or retyped, or a choice removed: every view
  # drops what no longer fits (View#fit_to_fields!).
  # A view whose public link that changes widens is switched off (#103:
  # Sharing.switch_off_widened); answers those sentences, for the member
  # whose change it was. names: deleted fields' names by key.
  def fit_views!(names: {})
    fields.reload
    views.reload.filter_map do |view|
      view.table = self
      breaks = view.fit_to_fields!(names: names)
      Sharing.switch_off_widened(view, breaks) if breaks.any?
    end
  end

  # The table's rows outside the trash, by parent_id alone: the caller has
  # decided access once, for the table.
  def live_rows = Page.rows.untrashed.where(parent_id: id)

  private
    # A table is made only by Page.add_table, so it always has its primary
    # field and a view; a row only by Rows::Write, which inserts it with its
    # values and change log (never through Active Record).
    def made_the_one_way
      errors.add(:base, "A row is added through Rows::Write") if row?
      errors.add(:base, "A table is added with Page.add_table") if table? && !@adding_table
    end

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
