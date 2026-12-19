# Writing a row's values, through Rows::Write: one or several cells from the
# grid (JSON), or the whole row from the row page's form. The form names the
# values it showed (expected), so only what the member changed is written,
# and a value someone else changed meanwhile answers 409 instead of being
# overwritten. With before_id (M7: a card dropped at a place in another
# column; empty: last) the row also moves, in the same write.
class Pages::ValuesController < ApplicationController
  include PageAccess

  rescue_from(Rows::Query::Invalid) { |invalid| render json: { errors: invalid.problems }, status: :unprocessable_entity }

  def update
    @page = find_row(:edit, params[:page_id])
    write = Rows::Write.new(Current.member)
    undo = {}
    result =
      if params.key?(:before_id)
        write.update_and_move(@page, plain(params[:values]), expected: expected, before: before_row)
      else
        write.update(@page, plain(params[:values]), expected: expected) { |edits| undo[@page.id] = edits }
      end
    respond_to do |format|
      format.html { result.ok? ? redirect_to(@page, notice: "Saved.") : show_again(result) }
      format.json do
        if result.ok?
          row = Rows::Json.rows([ result.row ], @page.table.fields.to_a, access: access).first
          render json: { row: row, undo: undo, changed: row[:values].slice(*result.changed.keys), tasks: result.tasks }
        else
          render json: { errors: result.problems }, status: result.conflict ? :conflict : :unprocessable_entity
        end
      end
    end
  end

  private
    # The row to go before: one of the same table (empty: last). Anything
    # else is refused before anything is written.
    def before_row
      given = params[:before_id]
      return nil if given.blank?
      raise Rows::Query::Invalid, [ "before_id is one row's id, or empty for last." ] unless given.is_a?(String) || given.is_a?(Integer)

      Page.rows.find_by(id: given.to_s, parent_id: @page.parent_id) || raise(Rows::Query::Invalid, [ "The row to go before is not in this table." ])
    end

    # The form sends it as JSON text, the grid as an object. Anything that is
    # not an object reaches Rows::Write as it is, and is refused there.
    def expected
      given = plain(params[:expected])
      return nil if given.blank?

      given.is_a?(String) ? JSON.parse(given) : given
    rescue JSON::ParserError
      given
    end

    # The row page again, with the member's text kept and the problems said:
    # a refused value's sentence beside its field (M14), the rest at the top.
    def show_again(result)
      @editable = true
      @field_problems = result.refused
      @problems = result.refused.empty? ? result.problems : []
      @submitted = plain(params[:values]).then { it.is_a?(Hash) ? it : {} }
      render "rows/show", status: result.conflict ? :conflict : :unprocessable_entity
    end
end
