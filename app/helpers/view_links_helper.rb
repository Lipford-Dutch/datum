# The share screen's account of a view's public link (#103), in words,
# before it is made and while it is on: the fields a visitor sees, the
# fields left out and why, and the view's filter.
module ViewLinksHelper
  OPERATOR_WORDS = {
    "is" => "is", "=" => "is", "is_not" => "is not", "!=" => "is not", "<" => "is less than", "<=" => "is at most",
    ">" => "is more than", ">=" => "is at least", "contains" => "contains", "does_not_contain" => "does not contain",
    "is_empty" => "is empty", "is_not_empty" => "is not empty", "is_error" => "is an error", "is_any_of" => "is any of",
    "is_none_of" => "is none of", "has_any_of" => "has any of", "has_all_of" => "has all of", "has_none_of" => "has none of",
    "within" => "is within"
  }.freeze
  NO_VALUE = %w[is_empty is_not_empty is_error].freeze

  # [fields shown, [[field, why] left out]] for view's link made by the
  # reader of sources (Computed::Sources, as they are now).
  def view_link_fields(view, sources)
    left_out = view.shown_fields.filter_map do |field|
      if sources.names_members?(field) then [ field, "it shows member names" ]
      elsif !sources.allowed?(field) then [ field, "it shows data from a table you cannot see" ]
      elsif !field.link? && sources.reads_own_rows?(field) then [ field, "it reads other rows of this table, which the view may not show" ]
      end
    end
    [ view.shown_fields - left_out.map(&:first), left_out ]
  end

  # The names of the fields a visitor sees, in order: those shown, and a
  # grid's grouping field even when the view hides it, since its values are
  # the group headings.
  def view_link_field_names(view, shown)
    names = shown.map(&:name)
    group = view.group_field if view.layout == "grid"
    names << "#{group.name} (as the group headings)" if group && !shown.include?(group)
    names
  end

  # What the view draws its rows by, as a sentence, or nil: a grid's
  # grouping, a board's columns, a calendar's dates. Headings show that
  # field's values even when the view hides the field.
  def view_drawn_by_words(view)
    if view.calendar? && view.start_field then "Placed on the calendar by #{[ view.start_field, view.end_field ].compact.map(&:name).to_sentence}"
    elsif view.board? && view.group_field then "In columns by #{view.group_field.name}"
    elsif view.group_field then "Grouped by #{view.group_field.name}, with each group's value as its heading"
    end
  end

  # The view's filter as a sentence: "Stage is Open, and Due is within this
  # week", or "every row" when it has none.
  def view_filter_words(view)
    by_key = view.table.fields.index_by(&:key)
    parts = Array(view.filters).filter_map do |filter|
      next unless filter.is_a?(Hash)

      any = filter["any"] || filter[:any]
      next filter_words(filter, by_key) unless any

      Array(any).filter_map { filter_words(it, by_key) }.to_sentence(two_words_connector: " or ", last_word_connector: ", or ").then { "(#{it})" }
    end
    parts.empty? ? "every row" : parts.to_sentence(two_words_connector: ", and ", last_word_connector: ", and ")
  end

  private
    def filter_words(filter, by_key)
      return unless filter.is_a?(Hash)

      filter = filter.stringify_keys
      field = by_key[filter["field"].to_s]
      return unless field

      op = filter["op"].to_s
      words = "#{field.name} #{OPERATOR_WORDS.fetch(op, op)}"
      return words if op.in?(NO_VALUE)
      return "#{words} #{filter["value"].to_s.humanize(capitalize: false)}" if op == "within"

      "#{words} #{Array(filter["value"]).map { filter_value(field, it) }.to_sentence(two_words_connector: " or ", last_word_connector: " or ")}"
    end

    def filter_value(field, value)
      return "me (no one, through a public link)" if field.type == "person" && value.to_s.strip.casecmp?(Rows::Query::ME)

      field.value_type.format(field.type == "multi_select" ? [ value ] : value).presence || value.to_s
    rescue StandardError # a value its type no longer reads: as it was saved
      value.to_s
    end
end
