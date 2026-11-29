# A table's fields: adding one, renaming it or editing its choices, and
# deleting it, through Fields::Shape. Forms get a redirect to the table;
# JSON gets the field, or 422 with the sentences.
class Pages::FieldsController < ApplicationController
  include PageAccess

  before_action :set_table
  before_action :set_field, only: %i[ update destroy ]

  def create
    attributes = params.fetch(:field, {})
    respond shape.add(name: attributes[:name], type: attributes[:type], options: options_from(attributes)), :created
  end

  def update
    attributes = params.fetch(:field, {})
    result = shape.rename(@field, attributes[:name]) if attributes.key?(:name)
    result = shape.update_choices(@field, choices_from(attributes)) if (result.nil? || result.ok?) && choices_given?(attributes)
    respond result || Fields::Shape::Result.new(field: @field, problems: []), :ok
  end

  def destroy
    name = @field.name
    result = shape.delete(@field)
    respond_to do |format|
      format.html { result.ok? ? redirect_to(@table, notice: "#{name} is deleted.") : redirect_to(@table, alert: result.problems.to_sentence) }
      format.json { result.ok? ? head(:no_content) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
    end
  end

  private
    def set_table
      @table = find_table(:edit, params[:page_id])
    end

    def set_field
      @field = @table.fields.find(params[:id])
    end

    def shape = Fields::Shape.new(Current.member, @table)

    def respond(result, status)
      respond_to do |format|
        format.html do
          if result.ok?
            redirect_to page_path(@table, anchor: "fields")
          else
            redirect_to page_path(@table, anchor: "fields"), alert: result.problems.to_sentence
          end
        end
        format.json do
          if result.ok?
            render json: { field: result.field }, status: status
          else
            render json: { errors: result.problems }, status: :unprocessable_entity
          end
        end
      end
    end

    # Options as sent; a form's choices arrive as text, one per line.
    def options_from(attributes)
      options = plain(attributes[:options]).to_h
      options = options.merge("choices" => lines(attributes[:choices_text])) if attributes.key?(:choices_text)
      options
    end

    def choices_given?(attributes)
      @field.type.in?(%w[single_select multi_select]) && (attributes.key?(:choices) || attributes.key?(:choices_text))
    end

    # The form lists each choice (id and name; a blank name removes it) and
    # takes new ones as text, one per line. JSON sends the whole list.
    def choices_from(attributes)
      given = plain(attributes[:choices])
      given = given.values if given.is_a?(Hash)
      kept = Array(given).reject { it.is_a?(Hash) && it["name"].to_s.strip.empty? }
      kept + lines(attributes[:choices_text])
    end

    def lines(text) = text.to_s.lines.map(&:strip).reject(&:empty?)
end
