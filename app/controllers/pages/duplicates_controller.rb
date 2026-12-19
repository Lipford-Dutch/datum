# Duplicating a table (structure-only or with rows) through Tables::Duplicate.
class Pages::DuplicatesController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    result = Tables::Duplicate.new(Current.member, table).call(
      name: params[:name],
      include_rows: params[:include_rows]
    )
    respond_to do |format|
      format.html do
        if result.ok?
          redirect_to page_path(result.table), notice: "#{result.table.name} is created."
        else
          redirect_to page_path(table), alert: result.problems.to_sentence
        end
      end
      format.json do
        if result.ok?
          render json: { table: { id: result.table.id, title: result.table.title } }, status: :created
        else
          render json: { errors: result.problems }, status: :unprocessable_entity
        end
      end
    end
  end
end
