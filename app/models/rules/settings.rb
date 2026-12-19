# A rule's settings as a member submits them (M12), checked against the
# table's fields and turned into what the rule keeps. Every problem is a
# sentence. Submitted (string keys, as the rule form sends them):
#
#   name, runs_per_hour
#   trigger: created | changed | date
#     changed: watch_field (a key), op, value (a list for "any of" and the
#              like: several values, or one text of names with commas)
#     date:    date_field (a key), offset_days and offset_side (before |
#              after), or offset (days, negative is before)
#   action: set_field | notify | webhook
#     set_field: set_field (a key), set_value (blank clears it)
#     notify:    notify ("member:<id>" or "field:<key>"), message
#     webhook:   url, allow_private ("1"; an owner's choice only)
#
# The hidden-values rule holds: a rule may name only fields whose values
# its maker may see (Computed::Sources), so neither its condition nor its
# message can be built from a table they may not view.
class Rules::Settings
  # Field types that never change after a row is added, or have no stored
  # value to compare (created and updated time are the row's own columns).
  NOT_WATCHED = %w[created_time updated_time autonumber].freeze
  # Text compares as text; any other value is cast by its type when saved.
  AS_TEXT = %w[text long_text email url phone].freeze
  NOT_SET = %w[link attachment].freeze
  OFFSET_RANGE = -365..365
  TICKED = %w[true 1 on yes ticked].freeze

  # A rule's settings as the form shows them (the shape this class takes),
  # for a reader (access): a value of a field they may not see is left blank.
  def self.given_for(rule, access)
    trigger, action = rule.trigger_settings, rule.action_settings
    sources = Computed::Sources.new(access)
    given = { "name" => rule.name, "trigger" => rule.trigger, "action" => rule.action, "runs_per_hour" => rule.runs_per_hour.to_s }
    case rule.trigger
    when "changed"
      field = rule.trigger_field
      given.merge!("watch_field" => trigger["field"], "op" => trigger["op"])
      given["value"] = form_value(field, trigger["value"], list: true) if field && sources.allowed?(field)
    when "date"
      days = trigger["offset"].to_i
      given.merge!("date_field" => trigger["field"], "offset_days" => days.abs.to_s, "offset_side" => days.negative? ? "before" : "after")
    end
    case rule.action
    when "set_field" then given.merge!("set_field" => action["field"], "set_value" => form_value(rule.action_field, action["value"]))
    when "notify"
      given.merge!("notify" => action["member"] ? "member:#{action["member"]}" : "field:#{action["person_field"]}", "message" => Rules::Message.new(rule).display)
    when "webhook" then given.merge!("url" => action["url"], "allow_private" => (action["allow_private"] ? "1" : "0"), "signing_format" => action["signing_format"] || "datum")
    end
    given
  end

  # A stored value as typed into the form: a choice by its name, a tick as "ticked".
  def self.form_value(field, value, list: false)
    return "" if field.nil? || value.nil?
    return (value == true ? "ticked" : "unticked") if field.type == "checkbox"
    return Array(value).map { form_value(field, it) }.join(", ") if list && value.is_a?(Array)

    type = field.value_type
    field.type == "multi_select" ? type.text([ value ]) : (field.computed? || field.type.in?(AS_TEXT) ? value.to_s : type.text(value))
  end

  attr_reader :problems

  # addresses: where webhooks may send, already looked up (#addresses).
  def initialize(table, member, given, rule: nil, addresses: {})
    @table = table
    @member = member
    @given = given.to_h.stringify_keys
    @rule = rule
    @fields = table.fields.to_a
    @by_key = @fields.index_by(&:key)
    @sources = Computed::Sources.new(Access.new(member))
    @problems = []
    @addresses = addresses
  end

  # The answer about the webhook's URL, for settings made inside a
  # transaction: looking a host up can take seconds, and every other write in
  # the workspace waits for a transaction.
  def addresses
    return {} unless @given["action"].to_s == "webhook"

    target = [ webhook_url, webhook_allow_private ]
    { target => refusal_of(*target) }
  end

  # The attributes to save, or nil with problems set.
  def attributes
    trigger = @given["trigger"].to_s
    action = @given["action"].to_s
    attributes = { trigger: trigger, action: action, runs_per_hour: runs_per_hour }
    attributes[:trigger_settings] = trigger_settings(trigger)
    attributes[:action_settings] = action_settings(action)
    @problems << "Choose when the rule runs." unless trigger.in?(Rule::TRIGGERS)
    @problems << "Choose what the rule does." unless action.in?(Rule::ACTIONS)
    attributes[:name] = name(attributes) if @problems.empty?
    @problems.empty? ? attributes : nil
  rescue Field::Type::Invalid => invalid
    @problems << invalid.message
    nil
  end

  # The fields a rule may watch for "a field changes to a value", and the
  # date fields for "a date arrives", that this member may see.
  def watchable = @fields.select { !it.type.in?(NOT_WATCHED) && @sources.allowed?(it) }

  def dates = @fields.select { it.type == "date" && @sources.allowed?(it) }

  def settable = @fields.select { !it.value_type.system? && !it.type.in?(NOT_SET) }

  def people = @fields.select { it.type == "person" }

  private
    def trigger_settings(trigger)
      case trigger
      when "changed" then condition
      when "date" then date_settings
      else {}
      end
    end

    def action_settings(action)
      case action
      when "set_field" then set_field
      when "notify" then notify
      when "webhook" then webhook
      else {}
      end
    end

    # The field named by key, if it is one of list and its maker may see
    # its values; otherwise a sentence (choose: none named; refuse: not one
    # of list).
    def field(key, list, choose:, refuse:)
      found = @by_key[key.to_s]
      raise Field::Type::Invalid, choose unless found
      raise Field::Type::Invalid, "You cannot use #{found.name} in a rule: it shows data you do not have access to." unless @sources.allowed?(found)
      raise Field::Type::Invalid, format(refuse, found.name) unless list.include?(found)

      found
    end

    def condition
      field = field(@given["watch_field"], watchable, choose: "Choose a field to watch.", refuse: "A rule cannot watch %s: it is set when a row is added.")
      op = @given["op"].to_s
      raise Field::Type::Invalid, "Choose how #{field.name} is compared." unless field.value_type.rule_operators.include?(op)

      value = operand(field, op)
      Rules::Condition.new(field, op, value).sql # checks the value as a view's filter would
      { "field" => field.key, "op" => op, "value" => value }
    end

    # The value as kept: text as given, any other cast by its type (a choice
    # by its id, so renaming it keeps the rule); a list for the "any of" ops.
    def operand(field, op)
      return nil if op.in?(Rules::Condition::NO_VALUE)
      return TICKED.include?(@given["value"].to_s.strip.downcase) if field.type == "checkbox"

      raw = @given["value"]
      if op.in?(Rules::Condition::MANY)
        list = raw.is_a?(Array) ? raw : raw.to_s.split(",")
        list = list.map { it.to_s.strip }.reject(&:empty?)
        raise Field::Type::Invalid, "#{field.name} needs at least one value to compare with." if list.empty?

        return list.map { one_operand(field, it) }.uniq
      end
      one_operand(field, raw.to_s.strip)
    end

    def one_operand(field, text)
      raise Field::Type::Invalid, "#{field.name} needs a value to compare with." if text.empty?
      return text if field.type.in?(AS_TEXT) || field.computed?

      value = field.value_type.cast(text)
      value = value.first if field.type == "multi_select"
      raise Field::Type::Invalid, "#{field.name} needs a value to compare with." if value.nil?

      value
    end

    def date_settings
      field = field(@given["date_field"], dates, choose: "Choose a date field.", refuse: "%s is not a date field.")
      { "field" => field.key, "offset" => offset }
    end

    def offset
      days = @given.key?("offset_days") ? @given["offset_days"] : @given["offset"]
      days = days.to_s.strip.empty? ? 0 : Integer(days.to_s.strip, 10)
      days = -days.abs if @given["offset_side"] == "before"
      raise Field::Type::Invalid, "The days before or after must be from 0 to #{OFFSET_RANGE.last}." unless OFFSET_RANGE.cover?(days)

      days
    rescue ArgumentError
      raise Field::Type::Invalid, "The days before or after must be a whole number."
    end

    def set_field
      field = field(@given["set_field"], settable, choose: "Choose a field to set.", refuse: "A rule cannot set %s: datum sets it, or it holds links or files.")
      raw = @given["set_value"]
      raw = raw.strip if raw.is_a?(String)
      value = field.type == "checkbox" ? field.value_type.cast(raw.presence || "false") : field.value_type.cast(raw.presence)
      { "field" => field.key, "value" => value }
    end

    def notify
      kind, id = @given["notify"].to_s.split(":", 2)
      message = Rules::Message.store(@given["message"], @fields)
      Rules::Message.keys(message).each { field(it, @fields, choose: "", refuse: "") }
      case kind
      when "member"
        member = Member.find_by(id: id.to_s.to_i)
        raise Field::Type::Invalid, "Choose a member to notify." unless member&.active?
        raise Field::Type::Invalid, "#{member.label} may not view #{@table.name}, so cannot be notified." unless Access.new(member).allow?(:view, @table)

        { "member" => member.id, "message" => message }
      when "field"
        { "person_field" => field(id, people, choose: "Choose a person field.", refuse: "%s is not a person field.").key, "message" => message }
      else raise Field::Type::Invalid, "Choose a member to notify."
      end
    end

    # Allowing private addresses is an owner's act for one URL. An owner
    # chooses it; anyone else keeps what an owner allowed only while the URL
    # stays the same, and cannot turn it on or carry it to another URL.
    def webhook
      url, allow_private = webhook_url, webhook_allow_private
      if !@member&.owner? && @given["allow_private"].to_s.in?(%w[1 true on]) && !allow_private
        raise Field::Type::Invalid, "Only an owner can let a rule reach a private address."
      end

      refused = @addresses.fetch([ url, allow_private ]) { refusal_of(url, allow_private) }
      raise Field::Type::Invalid, refused if refused

      signing_format = @given["signing_format"].to_s.strip.presence || "datum"
      unless signing_format.in?(Webhooks::Secrets::FORMATS)
        raise Field::Type::Invalid, "Signing format must be datum or standard."
      end

      result = { "url" => url, "allow_private" => allow_private }
      result["signing_format"] = signing_format if signing_format == "standard"
      result
    end

    def webhook_url = @given["url"].to_s.strip

    def webhook_allow_private = @member&.owner? ? @given["allow_private"].to_s.in?(%w[1 true on]) : owner_allowed?(webhook_url)

    # Why a rule may not send there, or nil.
    def refusal_of(url, allow_private)
      Webhooks::Address.check(url, allow_private: allow_private)
      nil
    rescue Webhooks::Address::Refused => refused
      Rules::Actions::Webhook.refusal(refused)
    end

    # Whether an owner allowed private addresses for this rule at this URL.
    def owner_allowed?(url)
      settings = @rule&.action == "webhook" ? @rule.action_settings : {}
      settings["allow_private"] == true && settings["url"] == url
    end

    def runs_per_hour
      given = @given["runs_per_hour"].to_s.strip
      return @rule&.runs_per_hour || Rule::RUNS_PER_HOUR if given.empty?

      number = Integer(given, 10)
      return number if Rule::RUNS_PER_HOUR_RANGE.cover?(number)

      raise ArgumentError
    rescue ArgumentError
      @problems << "A rule may run from #{Rule::RUNS_PER_HOUR_RANGE.first} to #{Rule::RUNS_PER_HOUR_RANGE.last.to_fs(:delimited)} times an hour."
      nil
    end

    # The name the member typed, or none: an unnamed rule is shown by its
    # sentence, built for each reader (Rule#label).
    def name(_attributes) = @given["name"].to_s.squish.truncate(Rule::NAME_MAXIMUM)
end
