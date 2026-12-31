# What a view's public link (#103) reaches, for Access to answer with: the
# view's table, as that view, and each row of it the view keeps now (its
# filter, and on a board not in a hidden column); a file only in a field
# the link shows, on a row it keeps.
#
# Like any public link it is a grant of its own: it stays on when its
# table is restricted, even from its maker. Its maker matters for two
# things only, both asked as they are now: values from other tables show
# only while the maker may view those tables (Access#vouched?), and the
# view must still be one the maker could share (View#public_link_problem:
# nothing drawn by a person field, nothing filtered, sorted or drawn by a
# field from a table the maker may not see). While it is not, the link
# opens nothing.
#
# The link keeps a fingerprint of what its view's rows are chosen and
# placed by (View#link_guard), made when the link is made and renewed when
# a member saves the view. A view that no longer matches it reaches nothing,
# and its link is switched off as it is found: whatever changed it, a link
# shows only what its maker saw when they made it or last saved the view.
# Field changes switch such links off at once, saying why
# (Sharing.check_view_links); a member's save that leaves a view unshareable
# does too (Sharing.switch_off_unshareable).
#
# One per Access, so per request: each row is asked about once.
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

    @drawable = view.present? && !view.form? && view.table_id == link.page_id && unchanged? &&
      view.public_link_problem(Computed::Sources.new(maker)).nil?
  end

  # Whether the view still matches the fingerprint kept with the link: the
  # backstop for any change no field change announced. One that does not is
  # switched off as it is found (Sharing.switch_off_changed).
  def unchanged?
    return true if view.link_guard_matches?(link.view_guard)

    Sharing.switch_off_changed(link)
    false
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

  # Which of ids, rows of the view's table, the view shows now: none while
  # the table is in the trash.
  def kept_ids(ids)
    return Set.new if ids.empty?

    rows_query.kept_ids(ids)
  rescue Rows::Query::Invalid, Access::Denied
    Set.new
  end

  # Whether a file is in an attachment field the link shows, on a row it
  # keeps: the fields a visitor sees (Computed::Sources#public_fields), so a
  # field shown since the link's guard was kept is not served either. paths:
  # the pages holding the file, each with its ancestors.
  def shows_file?(blob_id, paths)
    return false unless drawable?

    rows = paths.select { |page, table| page.row? && table&.id == link.page_id }.map(&:first)
    kept = kept_ids(rows.map(&:id).presence || [ 0 ])
    fields = Computed::Sources.new(@access).public_fields(view.table, view: view).select { it.type == "attachment" }
    rows.select { kept.include?(it.id) }.any? { |row| fields.any? { |field| field.value_type.holds?(field.value_type.read(row), blob_id) } }
  end

  # The view's rows as its link reads them: its own filter (Rows::Query
  # asks Access for the table, which is this link's). A board leaves out its
  # hidden columns, as it draws them.
  def rows_query(**options)
    Rows::Query.new(view.table, member: nil, access: @access, filters: filters, **options)
  end

  def filters = Array(view.filters) + view.board_column_filters
end
