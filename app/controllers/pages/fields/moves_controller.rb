# Reordering a table's fields: up or down one place from a form, or just
# before another field (before_id; none means last) from JSON.
class Pages::Fields::MovesController < ApplicationController
  include PageAccess

  def update
    table = find_table(:edit, params[:page_id])
    field = table.fields.find(params[:field_id])
    result = Fields::Shape.new(Current.member, table).move(field, before: before(table, field))
    respond_to do |format|
      format.html { redirect_to page_path(table, anchor: "fields"), (result.ok? ? :notice : :alert) => (result.problems.to_sentence.presence || "#{field.name} is moved.") }
      format.json { result.ok? ? head(:no_content) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
    end
  end

  private
    def before(table, field)
      fields = table.fields.to_a
      index = fields.index(field)
      case params[:direction]
      when "up" then fields[index - 1] if index > 0
      when "down" then fields[index + 2]
      else fields.find { it.id.to_s == params[:before_id].to_s }
      end
    end
end
