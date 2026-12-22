# Reading links and computed values for one member (or public link), for a
# block of rows at once. A value is shown only to a reader who may view
# every table it is derived from (Computed::Sources); anyone else gets how
# many values there are ({ "hidden" => n }), never a title or a value, and
# when the table is in the trash and they could restore it, that sentence
# ({ "trashed" => "Clients is in the trash" }). Rows in the trash drop out of
# what a link shows. A cell shows at most SHOWN linked rows or looked-up
# values, with how many more there are, so a block stays small.
#
# Titles are read in one query for the block; who may view each table is
# asked once per table. Through a view's public link (#103), a link to the
# view's own table names only the rows the view keeps (one query for the
# block): the others are left out, and not counted. An export (M13) reads every linked title and value
# (shown: ALL) and takes each value as text (export_text).
class Computed::Reading
  SHOWN = 20
  ALL = 1_000_000

  attr_reader :sources

  def initialize(table, fields, rows, access, sources: Computed::Sources.new(access), shown: SHOWN)
    @table = table
    @fields = fields
    @access = access
    @sources = sources
    @shown = shown
    @trashed = {}
    @kept = kept_own_rows(rows)
    @titles = titles(rows)
    @pending = fields.any?(&:computed?) ? Rows::Recalculation.pending(table) : Set.new
  end

  # The JSON value of field in row, as this reader may see it.
  def json(field, row)
    type = field.value_type
    value = type.read(row)
    return type.json(value) unless field.link? || field.computed?
    return hide(field, value) unless @sources.allowed?(field)

    case field.type
    when "link" then link(linked_ids(field, value))
    when "lookup" then lookup(type, value)
    else value
    end
  end

  # Whether the row's computed values are still being worked out (a
  # BulkTask has not reached it yet).
  def recalculating?(row) = @pending.include?(row.id)

  # A value as this reader may read it, as text (the row page, the public page).
  def text(field, row)
    value = json(field, row)
    return value["trashed"] if value.is_a?(Hash) && value["trashed"]
    return hidden_rows(value["hidden"], field.link? ? "row" : "value") if value.is_a?(Hash) && value["hidden"].to_i.positive?

    case field.type
    when "link" then link_text(value)
    else field.value_type.format(field.value_type.read(row))
    end
  end

  # A value as an export writes it (M13): plain text by its type, as a copy
  # from the grid reads (numbers in plain digits, dates as YYYY-MM-DD,
  # choices and people by name), a link by its rows' titles, and for a value
  # this reader may not see only how many there are.
  def export_text(field, row)
    value = json(field, row)
    return value["trashed"] if value.is_a?(Hash) && value["trashed"]
    return hidden_rows(value["hidden"], field.link? ? "row" : "value") if value.is_a?(Hash) && value["hidden"].to_i.positive?
    return link_text(value) if field.link?

    field.value_type.text(field.value_type.read(row))
  end

  def link_text(value)
    return "" unless value

    shown = value["rows"].map { it["title"].presence || "Untitled" }
    shown << "#{value["more"]} more" if value["more"].to_i.positive?
    shown.join(", ")
  end

  def hidden_rows(count, noun = "row") = "#{ActionController::Base.helpers.pluralize(count, noun)} you cannot see"

  private
    def link(value)
      ids = Array(value)
      return nil if ids.empty?

      shown = ids.first(@shown).filter_map { |id| (title = @titles[id]) && { "id" => id, "title" => title } }
      return nil if shown.empty? && ids.size <= @shown

      { "rows" => shown, "hidden" => 0, "more" => [ ids.size - @shown, 0 ].max }
    end

    def lookup(type, value)
      return value if type.error?(value) || value.nil?

      target = type.target_field&.value_type
      list = Array(value)
      items = list.first(@shown).map { target ? target.json(it) : it }
      list.size > @shown ? items + [ { "more" => list.size - @shown } ] : items
    end

    # How many values there are, and when a table they come from is in the
    # trash and this reader could restore it, that sentence instead.
    def hide(field, value)
      return nil if value.nil? || value == []

      count = value.is_a?(Array) ? value.size : 1
      trashed = trashed_sentence(field)
      trashed ? { "hidden" => count, "trashed" => trashed } : { "hidden" => count }
    end

    def trashed_sentence(field)
      @trashed.fetch(field.id) do
        table = @sources.tables(field).lazy.filter_map { Page.find_by(id: it, kind: "table") }.find(&:in_trash?)
        gone = table&.path&.find(&:trashed?)
        @trashed[field.id] = gone && @access.allow?(:edit, gone, trashed: true) ? "#{table.name.presence || "Untitled"} is in the trash" : nil
      end
    end

    # Through a view's link, the rows of its own table that the links in
    # this block name and the view keeps; nil for any other reader.
    def kept_own_rows(rows)
      view_link = @access.view_link if @access.respond_to?(:view_link)
      return unless view_link

      own = @fields.select { own_link?(it) }
      view_link.kept_ids(rows.flat_map { |row| own.flat_map { Array(row.values[it.key]) } }.uniq)
    end

    # The rows a link's value names that this reader may be told of.
    def linked_ids(field, value) = own_rows?(field) ? Array(value).select { @kept.include?(it) } : Array(value)

    def own_link?(field) = field.link? && field.options["table"] == @table.id

    # A link to its own table, read through a view's link.
    def own_rows?(field) = !@kept.nil? && own_link?(field)

    def titles(rows)
      links = @fields.select { it.link? && @sources.allowed?(it) }
      ids = rows.flat_map { |row| links.flat_map { |link| linked_ids(link, row.values[link.key]).first(@shown) } }.uniq
      ids.empty? ? {} : Page.rows.untrashed.where(id: ids).pluck(:id, :title).to_h
    end
end
