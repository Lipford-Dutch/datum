# The table page: its title and notes, its views as tabs, and the grid of the
# view being shown. The grid reads its rows as JSON; the page carries only
# the view and the members a person field can name (the fields come with
# the rows, so a table of 500 fields stays a small page).
module TablePage
  extend ActiveSupport::Concern

  private
    def show_table(table, view)
      @page = table
      @view = view
      @views = table.views.to_a
      @fields = table.fields.to_a
      @editable = access.allow?(:edit, table)
      @activity_page = table # the table's own log, below the table (M10)
      @members = Member.order(:name).map { { id: it.id, name: it.name, active: it.active? } }
      render "tables/show"
    end
end
