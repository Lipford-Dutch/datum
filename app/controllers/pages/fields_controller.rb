# A table's fields: adding one, renaming it or editing its choices, and
# deleting it, through Fields::Shape. Forms get a redirect to the table;
# JSON gets the field, or 422 with the sentences. A field's controls load
# on their own (edit), when its line in the table's field list is opened;
# as JSON, edit answers what the grid's menus need: the formula as written,
# the fields that read this one and a link's partner, for the warning
# before a delete. Options change here too: a computed field's or a link's
# (M6), and a number's or a date's, whose values are read again by them; the
# answer names any task working the table out again, and what the change
# did to views' public links (#103: notices, in the flash or the JSON).
class Pages::FieldsController < ApplicationController
  include PageAccess

  SHAPE = "A field is an object with a name, a type and options.".freeze

  before_action :set_table
  before_action :set_field, only: %i[ edit update destroy ]

  # What adding a link, lookup or rollup can name (Computed::Choices).
  def new
    respond_to do |format|
      format.html { redirect_to page_path(@table, anchor: "fields") }
      format.json { render json: Computed::Choices.new(@table, access).as_json }
    end
  end

  def edit
    respond_to do |format|
      format.html { render layout: false }
      format.json do
        partner = @field.link? ? @field.value_type.partner : nil
        names = Computed::Sources.new(access)
        render json: { field: Computed::Shown.new(access).field(@field), readers: shape.readers(@field), rules: Rules::Breaks.names(@field, access), formula: (@field.value_type.display if @field.type == "formula"),
          partner: partner && { name: (names.visible?(partner.table_id) ? partner.name : "its partner"), table: names.table_name(partner.table) } }
      end
    end
  end

  def create
    attributes = field_attributes or return
    respond shape.add(name: attributes[:name], type: attributes[:type].to_s, options: options_from(attributes)), :created
  end

  def update
    attributes = field_attributes or return
    result = shape.rename(@field, attributes[:name]) if attributes.key?(:name)
    result = shape.update_choices(@field, choices_from(attributes), shown: shown_from(attributes)) if (result.nil? || result.ok?) && choices_given?(attributes)
    if (result.nil? || result.ok?) && attributes.key?(:options)
      if @field.computed? || @field.link?
        result = shape.update_options(@field, options_from(attributes))
      elsif !@field.primary? && !@field.type.in?(Fields::Shape::SELECTS) && @field.value_type.option_specs.any?
        result = shape.retype(@field, type: @field.type, options: options_from(attributes))
      end
    end
    respond result || Fields::Shape::Result.new(field: @field, problems: [], choice: nil), :ok
  end

  def destroy
    name = @field.name
    result = shape.delete(@field)
    respond_to do |format|
      format.html { result.ok? ? redirect_to(@table, notice: [ "#{name} is deleted.", *result.notices ].join(" ")) : redirect_to(@table, alert: result.problems.to_sentence) }
      format.json do
        if !result.ok? then render(json: { errors: result.problems }, status: :unprocessable_entity)
        elsif result.notices.any? then render(json: { notices: result.notices })
        else head(:no_content)
        end
      end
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

    # The submitted field as a hash; a body of any other shape is refused.
    def field_attributes
      attributes = plain(params[:field]) || {}
      return attributes if attributes.is_a?(Hash)

      respond Fields::Shape::Result.new(field: @field, problems: [ SHAPE ], choice: nil), :ok
      nil
    end

    def respond(result, status)
      respond_to do |format|
        format.html do
          if result.ok?
            redirect_to page_path(@table, anchor: "fields"), notice: [ result.notice, *result.notices ].compact.join(" ").presence
          else
            redirect_to page_path(@table, anchor: "fields"), alert: result.problems.to_sentence
          end
        end
        format.json do
          if result.ok?
            render json: { field: Computed::Shown.new(access).field(result.field), tasks: result.tasks, formulas: result.formulas, formulas_to_check: result.to_check,
              notice: result.notice, notices: result.notices }, status: status
          else
            render json: { errors: result.problems }, status: :unprocessable_entity
          end
        end
      end
    end

    # Options as sent (Fields::Shape refuses any that are not an object); a
    # form's choices arrive as text, one per line, with a color by name.
    def options_from(attributes)
      options = plain(attributes[:options])
      return options unless attributes.key?(:choices_text) && (options.nil? || options.is_a?(Hash))

      (options || {}).merge("choices" => Field::Types::Choices.from_lines(attributes[:choices_text], attributes[:choice_colors]))
    end

    def choices_given?(attributes)
      @field.type.in?(Fields::Shape::SELECTS) && (attributes.key?(:choices) || attributes.key?(:choices_text))
    end

    # The form lists each choice (id and name; a blank name removes it) and
    # takes new ones as text, one per line. JSON sends the whole list.
    def choices_from(attributes)
      given = plain(attributes[:choices])
      given = given.values if given.is_a?(Hash)
      kept = Array(given).reject { it.is_a?(Hash) && it["name"].to_s.strip.empty? }
      kept + lines(attributes[:choices_text])
    end

    # The choice ids the form listed, so a choice added since is kept (the
    # form sends them; JSON that sends none replaces the whole list).
    def shown_from(attributes)
      shown = plain(attributes[:choices_shown])
      Array(shown).map(&:to_s) if shown
    end

    def lines(text) = text.to_s.lines.map(&:strip).reject(&:empty?)
end
