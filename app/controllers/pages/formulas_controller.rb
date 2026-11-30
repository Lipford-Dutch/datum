# The formula editor's check, as the member types: does the formula compile
# against the table's fields (and not close a loop), what kind of value it
# gives, and its result for the first few rows. With catalog=1, also the
# table's fields and the functions with their one-line help, to insert.
# Changes nothing; saving goes through the fields endpoints.
class Pages::FormulasController < ApplicationController
  include PageAccess

  PREVIEW_ROWS = 5

  def show
    table = find_table(:view, params[:page_id])
    field = formula_field(table)
    check = Computed::Check.new(table, field, params[:text].to_s, access: access)
    answer = check.result.merge(preview: check.preview(PREVIEW_ROWS))
    if params[:catalog].present?
      answer[:fields] = table.fields.reject { it.id == field.id }.map { { name: it.name, type: it.type } }
      answer[:functions] = Formula.functions.map { { name: it, help: Computed::Help.for(it) } }
    end
    render json: answer
  end

  private
    # The formula field being changed, or a new one (named as typed so far).
    def formula_field(table)
      found = table.fields.find_by(id: params[:field], type: "formula") if params[:field].present?
      found || table.fields.new(name: params[:name].to_s.squish.presence || "New formula", type: "formula")
    end
end
