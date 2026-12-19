# Bulk actions on selected rows of a table's grid: editing one field across
# many rows, moving many rows to the trash, or restoring them (undoing a bulk
# trash). Rows are identified either by { view, ranges: [[first, last]] }
# (matching Rows::Clear so selections spanning unloaded blocks work) or by
# explicit row_ids. Up to 500 rows run synchronously; more run in a BulkTask
# (202 Accepted).
class Pages::BulkActionsController < ApplicationController
  include PageAccess
  include QueryParams

  def create
    @table = find_table(:edit, params[:page_id])
    case params[:operation].to_s
    when "edit" then bulk_edit
    when "trash" then bulk_trash
    when "restore" then bulk_restore
    else
      render json: { errors: [ "Choose a bulk action: edit, trash, or restore." ] }, status: :unprocessable_entity
    end
  rescue Rows::Query::Invalid => invalid
    render json: { errors: invalid.problems }, status: :unprocessable_entity
  end

  private
    def bulk_edit
      ids = selected_ids
      clear = ActiveModel::Type::Boolean.new.cast(params[:clear])
      value = clear ? nil : plain(params[:value])
      undo = {}
      outcome = Rows::BulkEdit.start(Current.member, @table, ids, params[:field].to_s, value, undo: undo)
      if outcome.is_a?(BulkTask)
        render json: { task: outcome, rows: ids.size }, status: :accepted
      elsif outcome.ok?
        render json: { updated: outcome.changed, rows: ids.size, undo: undo }
      else
        render json: { errors: outcome.problems }, status: :unprocessable_entity
      end
    end

    def bulk_trash
      ids = selected_ids
      outcome = Rows::BulkTrash.start(Current.member, @table, ids)
      if outcome.is_a?(BulkTask)
        render json: { task: outcome, rows: ids.size }, status: :accepted
      else
        render json: { trashed: outcome.size, ids: outcome, rows: ids.size }
      end
    end

    def bulk_restore
      raw_ids = Array(plain(params[:row_ids])).filter_map { Integer(it.to_s, 10) rescue nil }.uniq.first(Rows::Query::MAXIMUM_IDS)
      ids = Rows::Write.new(Current.member).bulk_restore(@table, raw_ids)
      render json: { restored: ids.size, ids: ids }
    end

    def selected_ids
      if params[:ranges].present? && params[:view].present?
        view = @table.views.find(params[:view])
        Rows::Clear.ids(Current.member, view, plain(params[:ranges]), **view_query_overrides(view))
      elsif params[:row_ids].present?
        raw = Array(plain(params[:row_ids])).filter_map { Integer(it.to_s, 10) rescue nil }.uniq.first(Rows::Query::MAXIMUM_IDS)
        access.rows_of(@table).where(id: raw).pluck(:id)
      else
        []
      end
    end
end
