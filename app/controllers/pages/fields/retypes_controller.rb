# Retyping a field: first the dry run (how many values will not convert),
# shown before anything changes; then the change itself.
class Pages::Fields::RetypesController < ApplicationController
  include PageAccess

  before_action :set_field

  def edit
    @type = params[:type].presence || @field.type
    @options = target_options
    @preview = shape.preview_retype(@field, type: @type, options: @options)
    @readers = shape.readers(@field) # M6: what reads it is worked out again, and may show errors
    @rules = Rules::Breaks.names(@field, access) # M12: the rules that name it switch off
    respond_to do |format|
      format.html
      format.json { render json: { with_value: @preview.with_value, will_not_convert: @preview.will_not_convert, readers: @readers, rules: @rules } }
    end
  rescue Field::Type::Invalid => invalid
    respond_to do |format|
      format.html { redirect_to page_path(@table, anchor: "fields"), alert: invalid.message }
      format.json { render json: { errors: [ invalid.message ] }, status: :unprocessable_entity }
    end
  end

  def update
    result = shape.retype(@field, type: params[:type].to_s, options: target_options)
    respond_to do |format|
      format.html do
        if result.ok?
          redirect_to page_path(@table, anchor: "fields"), notice: [ "#{@field.name} is now #{result.field.value_type.label.downcase}.", *result.notices ].join(" ")
        else
          redirect_to page_path(@table, anchor: "fields"), alert: result.problems.to_sentence
        end
      end
      format.json { result.ok? ? render(json: { field: result.field, notices: result.notices }) : render(json: { errors: result.problems }, status: :unprocessable_entity) }
    end
  end

  private
    def set_field
      @table = find_table(:edit, params[:page_id])
      @field = @table.fields.find(params[:field_id])
    end

    def shape = Fields::Shape.new(Current.member, @table)

    # Options as sent (Fields::Shape refuses any that are not an object); a
    # form's choices arrive as text, one per line, with a color by name.
    def target_options
      options = plain(params[:options])
      return options unless params[:choices_text].present? && (options.nil? || options.is_a?(Hash))

      (options || {}).merge("choices" => Field::Types::Choices.from_lines(params[:choices_text], plain(params[:choice_colors])))
    end
end
