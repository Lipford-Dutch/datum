# The table page: its title and notes, its views as tabs, and the view being
# shown, drawn by its layout's partial (View::Layouts). The grid reads its
# rows as JSON; the page carries only the view and the members a person
# field can name (the fields come with the rows, so a table of 500 fields
# stays a small page). A form refused when sent shows again with status 422.
module TablePage
  extend ActiveSupport::Concern

  private
    def show_table(table, view, status: :ok)
      @page = table
      @view = view
      @views = table.views.to_a
      @fields = table.fields.to_a
      @editable = access.allow?(:edit, table)
      @activity_page = table # the table's own log, below the table (M10)
      @import = Import.underway.find_by(table_id: table.id) # M13: rows still coming in
      @duplicate = table.bulk_tasks.where(kind: "duplicate").where.not(state: "done").last # #96: rows still being copied
      @members = Member.includes(:owner).order(:name).map { { id: it.id, name: it.label, active: it.active? } }
      render "tables/show", status: status
    end
end
