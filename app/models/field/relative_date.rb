# The relative dates a date filter can name with the "within" operator
# (#77): a span of days counted from today on the workspace's clock (Clock),
# worked out each time the filter is read, so one saved view shows this
# week's rows next week too. A week starts on the workspace's week_start, as
# calendars do. Each span is [first day, the day after the last); overdue has
# no first day: everything before today.
module Field::RelativeDate
  PRESETS = %w[today yesterday tomorrow this_week past_7_days next_7_days this_month overdue].freeze

  module_function

  # [first day or nil, day after the last] for a preset, or nil for a word
  # that is not one.
  def days(preset, today: Clock.today, week_start: Workspace.pick(:week_start) || 0)
    case preset.to_s
    when "today" then [ today, today + 1 ]
    when "yesterday" then [ today - 1, today ]
    when "tomorrow" then [ today + 1, today + 2 ]
    when "this_week"
      first = today - ((today.wday - week_start) % 7)
      [ first, first + 7 ]
    when "past_7_days" then [ today - 6, today + 1 ]
    when "next_7_days" then [ today, today + 7 ]
    when "this_month" then [ today.beginning_of_month, today.next_month.beginning_of_month ]
    when "overdue" then [ nil, today ]
    end
  end

  # The sentence a word that is not a preset gets.
  def refusal(field) = "#{field.name} takes a relative date: #{PRESETS.to_sentence(last_word_connector: " or ")}."

  # [sql, *bounds] keeping rows whose sql value falls in the preset's days;
  # bound turns a day into the value it is compared with as stored.
  def filter_sql(sql, preset, field, &bound)
    first, last = days(preset)
    raise Field::Type::Invalid, refusal(field) unless last

    first ? [ "(#{sql} >= ? AND #{sql} < ?)", bound.(first), bound.(last) ] : [ "#{sql} < ?", bound.(last) ]
  end
end
