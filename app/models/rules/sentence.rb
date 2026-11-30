# A rule in plain words (M12): "When Status becomes Done, notify Sam",
# "When a row is added, set Paid to Yes", "3 days before Due, call the
# webhook at example.com". Fields read by their names now; values as their
# type shows them (a choice by its name, a tick as Yes). Read for a member
# (access), a value of a field derived from a table they may not view reads
# "a value you cannot see".
class Rules::Sentence
  BECOMES = {
    "is" => "becomes", "=" => "becomes", "is_not" => "becomes something other than", "!=" => "becomes something other than",
    "<" => "becomes less than", "<=" => "becomes at most", ">" => "becomes more than", ">=" => "becomes at least",
    "contains" => "comes to contain", "does_not_contain" => "no longer contains",
    "is_empty" => "becomes empty", "is_not_empty" => "is filled in", "is_error" => "becomes an error",
    "is_any_of" => "becomes any of", "is_none_of" => "becomes none of",
    "has_any_of" => "comes to have any of", "has_all_of" => "comes to have all of", "has_none_of" => "comes to have none of"
  }.freeze

  # The words for each operator, as the rule form lists them.
  def self.operator_words(op) = BECOMES.fetch(op, op)

  def initialize(rule, access: nil)
    @rule = rule
    @sources = access && Computed::Sources.new(access)
  end

  def to_s = "#{trigger}, #{action}"

  def trigger
    settings = @rule.trigger_settings
    case @rule.trigger
    when "created" then "When a row is added"
    when "changed" then "When #{condition(settings)}"
    when "date" then date(settings)
    end
  end

  def action
    settings = @rule.action_settings
    case @rule.action
    when "set_field"
      field = @rule.action_field
      settings["value"].nil? ? "clear #{name(field)}" : "set #{name(field)} to #{shown(field, settings["value"])}"
    when "notify"
      settings["member"] ? "notify #{Member.find_by(id: settings["member"])&.label || "a former member"}" : "notify the member in #{name(@rule.action_field)}"
    when "webhook" then "call the webhook at #{host(settings["url"])}"
    end
  end

  private
    def condition(settings)
      field = @rule.trigger_field
      op = settings["op"]
      return "#{name(field)} is #{settings["value"] == true ? "ticked" : "unticked"}" if field&.type == "checkbox"
      return "#{name(field)} #{BECOMES.fetch(op, op)}" if op.in?(Rules::Condition::NO_VALUE)
      return "#{name(field)} #{BECOMES.fetch(op, op)} a value you cannot see" if field && @sources && !@sources.allowed?(field)

      "#{name(field)} #{BECOMES.fetch(op, op)} #{Array(settings["value"]).map { shown(field, it) }.to_sentence(last_word_connector: " or ", two_words_connector: " or ")}"
    end

    def date(settings)
      days = settings["offset"].to_i
      field = name(@rule.trigger_field)
      return "When #{field} arrives" if days.zero?

      "#{ActionController::Base.helpers.pluralize(days.abs, "day")} #{days.negative? ? "before" : "after"} #{field}"
    end

    def name(field) = field&.name || "a deleted field"

    # A stored value as the field shows it; a choice id names its choice.
    def shown(field, value)
      return value.to_s unless field

      text = field.value_type.format(field.type == "multi_select" ? [ value ] : value)
      text.presence || value.to_s
    end

    def host(url)
      URI.parse(url.to_s).host || url.to_s
    rescue URI::InvalidURIError
      url.to_s
    end
end
