# Bulk actions on selected rows of a table's grid: editing one field across
# many rows, moving many rows to the trash, or restoring them (undoing a bulk
# trash). Rows are named as SelectionParams takes them: row_ids for the rows
# the grid has loaded, view and ranges for the rest (a stale selection is
# refused with 409). Up to 500 rows run synchronously; more run in a BulkTask
# (202 Accepted). An empty value is refused unless clear is asked for.
class Pages::BulkActionsController < ApplicationController
  include PageAccess
  include SelectionParams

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
      clear = ActiveModel::Type::Boolean.new.cast(params[:clear])
      value = clear ? nil : plain(params[:value])
      if !clear && empty?(value)
        return render json: { errors: [ "Choose a value, or tick Clear value." ] }, status: :unprocessable_entity
      end

      ids = selected_ids(@table)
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
      ids = selected_ids(@table)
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

    # Nothing chosen: no value, text of only spaces (any kind), or a list or
    # hash of nothing else. false and 0 are values.
    def empty?(value)
      case value
      when nil then true
      when String then value.match?(/\A[[:space:]]*\z/)
      when Array then value.all? { empty?(it) }
      when Hash then value.values.all? { empty?(it) }
      else false
      end
    end
end
