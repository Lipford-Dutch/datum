# Duplicating a table through Tables::Duplicate: its fields and views in the
# request, its rows (when asked) in the background (Tables::Duplicate::Rows).
# The copy's page shows how far the rows have got (show, its progress frame)
# and offers to copy the rest of a copy that stopped (update).
class Pages::DuplicatesController < ApplicationController
  include PageAccess

  def show
    table = find_table(:view, params[:page_id])
    task = table.bulk_tasks.where(kind: "duplicate").order(:id).last
    task.enqueue if task&.stale?
    render partial: "pages/duplicates/progress", locals: { table: table, task: task, editable: access.allow?(:edit, table) }
  end

  def create
    table = find_table(:edit, params[:page_id])
    result = Tables::Duplicate.new(Current.member, table).call(
      name: params[:name], include_rows: params[:include_rows], copy_links: params.fetch(:copy_links, true)
    )
    respond_to do |format|
      format.html do
        if result.ok?
          redirect_to page_path(result.table), notice: notice(result)
        else
          redirect_to page_path(table), alert: result.problems.to_sentence
        end
      end
      format.json do
        if result.ok?
          render json: { table: { id: result.table.id, title: result.table.title }, task: result.task, left_out: result.left_out }.compact, status: :created
        else
          render json: { errors: result.problems }, status: :unprocessable_entity
        end
      end
    end
  end

  def update
    table = find_table(:edit, params[:page_id])
    task = table.bulk_tasks.find_by!(kind: "duplicate", state: "stopped")
    task.update!(member: Current.member)
    task.enqueue
    redirect_to page_path(table)
  end

  private
    def notice(result)
      sentences = [ "#{result.table.name} is created." ]
      sentences << "Its rows are being copied." if result.task
      sentences << "Not copied: #{result.left_out.to_sentence}." if result.left_out.any?
      sentences.join(" ")
    end
end
