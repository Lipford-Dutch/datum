# A calendar's JSON (calendar_controller.js): the rows dated in a range
# (from, to: the days on screen, to not included) a page at a time, or with
# undated=1 the rows with no date. Dragging a row to a day writes through
# PATCH /pages/:row/values, like any edit.
class Pages::Views::CalendarsController < ApplicationController
  include PageAccess

  def show
    table = find_table(:view, params[:page_id])
    view = table.views.find(params[:view_id])
    raise ActiveRecord::RecordNotFound unless view.calendar?

    calendar = Views::Calendar.new(view, Current.member)
    offset = params.fetch(:offset, 0)
    result = params[:undated].present? ? calendar.undated(offset: offset) : calendar.rows(from: params[:from], to: params[:to], offset: offset)
    render json: { rows: Rows::Json.rows(result.rows, result.fields), total: result.total }
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end
end
