# Duplicating a view, with all its settings, just after it.
class Pages::Views::DuplicatesController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    result = Views::Edit.new(Current.member, table).duplicate(table.views.find(params[:view_id]))
    respond_to do |format|
      format.html { result.ok? ? redirect_to(page_view_path(table, result.view)) : redirect_to(page_path(table), alert: result.problems.to_sentence) }
      format.json { result.ok? ? render(json: { view: Computed::Shown.new(access).view(result.view) }, status: :created) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
    end
  end
end
