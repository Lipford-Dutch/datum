# The rows a link field can name, for its editor: the linked table's rows
# whose title holds what was typed (searched on the server, LIMIT at most),
# or with nothing typed, the ones changed most recently first. Only for a
# member who may view the linked table: anyone else gets 404, as for any
# page they may not see.
class Pages::Fields::LinkRowsController < ApplicationController
  include PageAccess

  LIMIT = 20

  def index
    table = find_table(:view, params[:page_id])
    field = table.fields.find_by!(id: params[:field_id], type: "link")
    target = field.value_type.target
    raise ActiveRecord::RecordNotFound unless target && access.allow?(:view, target)

    rows = target.live_rows
    query = params[:q].to_s.squish
    rows = query.empty? ? rows.order(updated_at: :desc, id: :desc) : rows.where("instr(lower(title), lower(?)) > 0", query).order(:position, :id)
    render json: { table: { id: target.id, name: target.name, editable: access.allow?(:edit, target), primary: target.primary_field&.key },
      rows: rows.limit(LIMIT).pluck(:id, :title).map { |id, title| { id: id, title: title } } }
  end
end
