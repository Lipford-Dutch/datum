# A view through its public link (#103), signed out, read only: its fields
# in its order and the rows its filter keeps, in its order, drawn on the
# server in its layout. A grid 50 rows at a time, with its groups' headings;
# a board's shown columns, CARDS cards each; a calendar a month at a time,
# with its rows that have no date. The view's own filter, sorts and
# grouping always apply (Access::ViewLink); a visitor chooses only the
# batch of rows and the month, and both are read whatever was sent.
#
# The link opens its own view and nothing else: another view, the table's
# page, or a view that can no longer be drawn for it, is 404. Values leave
# through Computed::Reading, for the fields Computed::Sources#public_fields
# gives a view link: never a person field, nor one from a table the link's
# maker may not view now.
class Public::ViewsController < Public::BaseController
  ROWS_PER_PAGE = 50
  CARDS = 50 # cards a board column draws; it says how many more there are
  ENTRIES_PER_DAY = 5 # entries a calendar day draws; it says how many more there are
  MONTHS = 1..9999 # years a calendar opens at

  layout "public"

  rescue_from Rows::Query::Invalid, with: :render_not_found
  before_action :html_only, :set_view

  def show
    case @view.layout
    when "board" then show_board
    when "calendar" then show_calendar
    else show_grid
    end
  end

  private
    # The link's own view, while it may be drawn for it; otherwise 404.
    # Access is asked whatever was sent, so no answer skips the check.
    def set_view
      view = link.view if link&.view_link? && link.view_id.to_s == view_param.to_s
      raise ActiveRecord::RecordNotFound unless access.allow?(:view, view&.table) && view

      @view = view
      @table = view.table
      @fields = Computed::Sources.new(access).public_fields(@table, view: @view)
    end

    def view_param = params[:id]

    # The rows are read; before they are drawn, is the link still on? A
    # field change that switches it off does so in its own transaction, so
    # one that committed after this request's check is seen here (one query).
    def still_on!
      raise ActiveRecord::RecordNotFound unless Share.where(id: link.id).switched_on.exists?
    end

    def view_link = access.view_link

    def show_grid
      @rows = rows_in_batch(ROWS_PER_PAGE) do |batch|
        view_link.rows_query(sorts: @view.sorts, group_by: @view.group_by, offset: (batch - 1) * ROWS_PER_PAGE, limit: ROWS_PER_PAGE).result
      end
      still_on!
      render :grid
    end

    # Each column shown, in the field's order, with its first cards.
    def show_board
      board = Views::Board.new(@view, nil, access: access)
      @group = board.field
      @columns = board.columns.reject(&:hidden).map { [ it, board.cards(it.id, limit: CARDS) ] }
      still_on!
      render :board
    end

    def show_calendar
      calendar = Views::Calendar.new(@view, nil, access: access)
      @month = month_param
      week_start = Workspace.current.week_start
      @first = @month - ((@month.wday - week_start) % 7)
      last = @month.end_of_month
      @last = last + ((week_start - 1 - last.wday) % 7)
      @dated = calendar.rows(from: @first.iso8601, to: (@last + 1).iso8601)
      @days = by_day(@dated.rows)
      @undated = calendar.undated
      still_on!
      render :calendar
    end

    # Each day on screen with the rows on it, in date order: a row with an
    # end date is on every day from its date to its end.
    def by_day(rows)
      days = Hash.new { |hash, day| hash[day] = [] }
      rows.each do |row|
        start = day_of(@view.start_field, row) or next
        finish = [ day_of(@view.end_field, row), start ].compact.max
        ([ start, @first ].max..[ finish, @last ].min).each { days[it] << row }
      end
      days
    end

    # The day a date field (or a formula's date) puts row on, on the workspace's clock.
    def day_of(field, row)
      value = field&.value_type&.read(row)
      return unless value.is_a?(String)

      value.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(value) : Clock.local(value).to_date
    rescue ArgumentError, Date::Error
      nil
    end

    # ?month=YYYY-MM, or this month on the workspace's clock for anything else.
    def month_param
      text = params[:month]
      month = Date.new(text[0, 4].to_i, text[5, 2].to_i, 1) if text.is_a?(String) && text.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/)
      month&.year&.in?(MONTHS) ? month : Clock.today.beginning_of_month
    end
end
