# The rows a link field can name, for its editor: the linked table's rows
# whose title holds what was typed (searched on the server, LIMIT at most),
# or with nothing typed, the ones changed most recently first. Only for a
# member who may view the linked table: anyone else gets 404, as for any
# page they may not see. ids= (row ids, commas between) answers those rows
# instead, at most Field::Types::Link::MAXIMUM_FILTER_ROWS: a filter (#77)
# shows the titles of the rows it names.
class Pages::Fields::LinkRowsController < ApplicationController
  include PageAccess

  LIMIT = 20

  def index
    table = find_table(:view, params[:page_id])
    field = table.fields.find_by!(id: params[:field_id], type: "link")
    target = field.value_type.target
    raise ActiveRecord::RecordNotFound unless target && access.allow?(:view, target)

    rows, limit = params.key?(:ids) ? named(target) : found(target)
    render json: { table: { id: target.id, name: target.name, editable: access.allow?(:edit, target), primary: target.primary_field&.key },
      rows: rows.limit(limit).pluck(:id, :title).map { |id, title| { id: id, title: title } } }
  end

  private
    def found(target)
      rows = target.live_rows
      query = params[:q].to_s.squish
      [ query.empty? ? rows.order(updated_at: :desc, id: :desc) : rows.where("instr(lower(title), lower(?)) > 0", query).order(:position, :id), LIMIT ]
    end

    def named(target)
      maximum = Field::Types::Link::MAXIMUM_FILTER_ROWS
      ids = params[:ids].to_s.split(",").filter_map { Integer(it.strip, 10, exception: false) }.first(maximum)
      [ target.live_rows.where(id: ids).order(:position, :id), maximum ]
    end
end
