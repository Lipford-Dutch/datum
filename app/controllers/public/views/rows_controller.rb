# A row through a view's public link (#103): opened from the view's grid,
# board or calendar, it shows its title and the view's fields, and a way
# back; never its notes, comments or activity. Only a row the view keeps
# now opens (Access::ViewLink); any other, a linked row of another table
# among them, is 404, as a row that does not exist.
class Public::Views::RowsController < Public::ViewsController
  def show
    @row = Page.find_by(id: params[:id])
    raise ActiveRecord::RecordNotFound unless @row&.row? && access.allow?(:view, @row)

    still_on!
  end

  private
    def view_param = params[:view_id]
end
