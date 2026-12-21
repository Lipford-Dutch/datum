# What a view's public link (#103) reaches, for Access to answer with: the
# view's table, as that view, and each row of it the view keeps now (its
# filter, and on a board not in a hidden column); a file only in a field
# the view shows, on a row it keeps. Nothing at all while the view cannot be
# drawn for a visitor (View#public_link_problem, asked as the link's maker
# is now): a link whose view came to need a person field, or a table its
# maker may no longer see, opens nothing until it can be drawn again.
#
# One per Access, so per request: the maker is read as they are now, and
# each row is asked about once.
class Access::ViewLink
  attr_reader :link

  # access: the link's own Access, which the view's rows are read through.
  def initialize(link, access)
    @link = link
    @access = access
    @kept = {}
  end

  def view = link.view

  # The maker of the link, asked as they are now: a deactivated or removed
  # member may see nothing, so their link shows nothing from another table.
  def maker = @maker ||= Access.new(link.created_by)

  def drawable?
    return @drawable if defined?(@drawable)

    @drawable = view.present? && !view.form? && view.table_id == link.page_id &&
      view.public_link_problem(Computed::Sources.new(maker)).nil?
  end

  # path: a page and its ancestors, nearest first.
  def reaches?(path)
    return false unless drawable?

    page = path.first
    if page.nil? then false
    elsif page.table? then page.id == link.page_id
    elsif page.row? then path.second&.id == link.page_id && keeps?(page)
    else false
    end
  end

  # Whether row is a row the view shows now.
  def keeps?(row)
    @kept.fetch(row.id) { @kept[row.id] = rows_query.include?(row) }
  rescue Rows::Query::Invalid
    @kept[row.id] = false
  end

  # Whether blob is a file in an attachment field the view shows, on row.
  def shows_file?(row, blob)
    view.shown_fields.select { it.type == "attachment" }.any? do |field|
      field.value_type.blobs(field.value_type.read(row)).any? { it.id == blob.id }
    end
  end

  # The view's rows as its link reads them: its own filter (Rows::Query
  # asks Access for the table, which is this link's). A board leaves out its
  # hidden columns, as it draws them.
  def rows_query(**options)
    Rows::Query.new(view.table, member: nil, access: @access, filters: filters, **options)
  end

  def filters
    list = Array(view.filters)
    return list unless view.board? && (field = view.group_field)

    hidden = view.hidden_columns - [ View::NO_VALUE ]
    list += [ { "field" => field.key, "op" => "is_none_of", "value" => hidden } ] if hidden.any?
    list += [ { "field" => field.key, "op" => "is_not_empty" } ] if view.hidden_columns.include?(View::NO_VALUE)
    list
  end
end
