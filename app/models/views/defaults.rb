# The settings a new view of a layout starts with, before the member's own:
# a board groups by the table's first single select and a calendar places
# rows by its first date field; both show the next two fields on each card.
class Views::Defaults
  def initialize(table, layout)
    @table = table
    @layout = layout
  end

  # Merged under the member's settings (theirs win).
  def merge(settings) = defaults.merge(settings)

  private
    def defaults
      case @layout
      when "board" then board
      when "calendar" then calendar
      else {}
      end
    end

    def fields = @table.fields.to_a

    def board
      select = fields.find { it.type == "single_select" }
      { "group_by" => (select && { "field" => select.key, "direction" => "asc" }), "card_fields" => card_fields(select) }
    end

    def calendar
      date = fields.find { it.type == "date" }
      { "date_field" => date&.key, "card_fields" => card_fields(date) }
    end

    def card_fields(used)
      fields.reject { it.primary? || it == used || it.type.in?(%w[long_text attachment]) }.first(2).map(&:key)
    end
end
