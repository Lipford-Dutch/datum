# A "notify a member" rule's message (M12): text with field values in
# braces, "{Name} is done". It is kept with field keys ("{f12} is done"),
# so renaming a field keeps the message, and shown with the names as they
# are now. When the rule runs, each value is read for the member notified,
# through Computed::Reading, so a value from a table they may not view is
# only "1 value you cannot see", never the value.
class Rules::Message
  MAXIMUM = 500
  KEY = /\{(f[0-9]+)\}/
  NAME = /\{([^{}]+)\}/

  # The field keys a stored message names.
  def self.keys(stored) = stored.to_s.scan(KEY).flatten.uniq

  def initialize(rule)
    @rule = rule
  end

  # Text as typed, with names in braces, to the stored form with keys.
  # Raises Field::Type::Invalid for a name the table has no field for.
  def self.store(text, fields)
    text = text.to_s.strip
    raise Field::Type::Invalid, "The message is longer than #{MAXIMUM} characters." if text.length > MAXIMUM

    by_name = fields.index_by { it.name.downcase }
    text.gsub(NAME) do
      field = by_name[Regexp.last_match(1).strip.downcase] or
        raise Field::Type::Invalid, "There is no field called #{Regexp.last_match(1).strip.truncate(40)} in this table to put in the message."
      "{#{field.key}}"
    end
  end

  # The stored message with the fields' names now, as a member edits it.
  def display
    stored.gsub(KEY) { "{#{@rule.fields_by_key[Regexp.last_match(1)]&.name || "a deleted field"}}" }
  end

  # The message for the member reading it (access): each value as they may
  # read it. With no message, the rule as they may read it and the row.
  def render(row, access)
    return "#{@rule.label(access: access)}: #{row.name}".truncate(MAXIMUM) if stored.blank?

    fields = @rule.fields_by_key
    reading = Computed::Reading.new(@rule.table, fields.values, [ row ], access)
    stored.gsub(KEY) do
      field = fields[Regexp.last_match(1)]
      field ? reading.text(field, row).presence || "(empty)" : "(a deleted field)"
    end.truncate(MAXIMUM)
  end

  private
    def stored = @rule.action_settings["message"].to_s
end
