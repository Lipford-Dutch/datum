# Adding one choice to a select field (the grid's "Add a choice"), through
# Fields::Shape#add_choice: never a whole list, so two members adding at
# once both keep theirs. Answers the field and the choice.
class Pages::Fields::ChoicesController < ApplicationController
  include PageAccess

  def create
    table = find_table(:edit, params[:page_id])
    field = table.fields.find(params[:field_id])
    return render(json: { errors: [ "#{field.name} has no choices." ] }, status: :unprocessable_entity) unless field.type.in?(Fields::Shape::SELECTS)

    result = Fields::Shape.new(Current.member, table).add_choice(field, plain(params[:name]))
    if result.ok?
      render json: { field: result.field, choice: result.choice }, status: :created
    else
      render json: { errors: result.problems }, status: :unprocessable_entity
    end
  end
end
