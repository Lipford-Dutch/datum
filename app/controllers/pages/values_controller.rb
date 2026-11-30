# Writing a row's values, through Rows::Write: one or several cells from the
# grid (JSON), or the whole row from the row page's form. The form names the
# values it showed (expected), so only what the member changed is written,
# and a value someone else changed meanwhile answers 409 instead of being
# overwritten.
class Pages::ValuesController < ApplicationController
  include PageAccess

  def update
    @page = find_row(:edit, params[:page_id])
    result = Rows::Write.new(Current.member).update(@page, plain(params[:values]), expected: expected)
    respond_to do |format|
      format.html { result.ok? ? redirect_to(@page, notice: "Saved.") : show_again(result) }
      format.json do
        if result.ok?
          row = Rows::Json.rows([ result.row ], @page.table.fields.to_a, access: access).first
          render json: { row: row, changed: row[:values].slice(*result.changed.keys), tasks: result.tasks }
        else
          render json: { errors: result.problems }, status: result.conflict ? :conflict : :unprocessable_entity
        end
      end
    end
  end

  private
    # The form sends it as JSON text, the grid as an object. Anything that is
    # not an object reaches Rows::Write as it is, and is refused there.
    def expected
      given = plain(params[:expected])
      return nil if given.blank?

      given.is_a?(String) ? JSON.parse(given) : given
    rescue JSON::ParserError
      given
    end

    # The row page again, with the member's text kept and the problems said.
    def show_again(result)
      @editable = true
      @problems = result.problems
      @submitted = plain(params[:values]).then { it.is_a?(Hash) ? it : {} }
      render "rows/show", status: result.conflict ? :conflict : :unprocessable_entity
    end
end
