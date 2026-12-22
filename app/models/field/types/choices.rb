# What single and multi select share: the choices, kept in the field's
# options with a stable id each, so rows store ids and renaming a choice
# touches no row. An id is opaque ("opt_" and 10 random characters), and no
# choice may be named in that shape, so an id can never be mistaken for a
# name or the other way round.
module Field::Types::Choices
  extend ActiveSupport::Concern

  MAXIMUM = 200
  NAME_MAXIMUM = 100
  ID_FORMAT = /\Aopt_[0-9a-z]{10}\z/
  # In the order a new choice takes them (DESIGN.md §6; tokens.css --option-*).
  COLORS = %w[gray red orange yellow green blue purple pink].freeze

  # A choice's color as stored, or gray.
  def self.color(choice) = choice["color"].presence_in(COLORS) || COLORS.first

  # Names, one per line, as choices. colors ({ "0" => { "name", "color" } },
  # as the field forms send them: tables/_type_options) gives a name its color.
  def self.from_lines(text, colors = nil)
    colors = colors.to_unsafe_h if colors.respond_to?(:to_unsafe_h)
    by_name = (colors.is_a?(Hash) ? colors.values : []).grep(Hash).to_h { [ it["name"].to_s.squish.downcase, it["color"] ] }
    text.to_s.lines.map(&:strip).reject(&:empty?).map do |name|
      color = by_name[name.squish.downcase]
      color.is_a?(String) && color.present? ? { "name" => name, "color" => color } : name
    end
  end

  class_methods do
    def option_specs = [ { name: "choices", label: "Choices", kind: :choices, default: [] } ]
  end

  # Each choice with its color, gray when it has none.
  def choices = Array(options["choices"]).map { it.merge("color" => Field::Types::Choices.color(it)) }

  def public_options = options.merge("choices" => choices)

  # The choices a value holds (an id or a list of ids), in the field's order.
  def chosen(value)
    ids = Array(value)
    choices.select { it["id"].in?(ids) }
  end

  # Choices submitted as names, or { "id", "name", "color" } to keep, rename
  # or recolor one. A name the field already has (ignoring capitals) is that
  # choice, id and color, unless its id is given elsewhere in the list (#92:
  # the API and MCP send whole lists by name, and a new id would blank every
  # row). Any other name gets a new id; an id the field does not have is
  # refused. A choice keeps its color unless one is given; a new one without
  # a color takes the one the field uses least (COLORS breaks ties).
  def clean_options(raw, current: {})
    raw = options_hash(raw)
    return { "choices" => Array(current["choices"]) } unless raw.key?("choices")

    known = Array(current["choices"]).index_by { it["id"] }
    list = choice_list(raw["choices"])
    free = known.except(*list.filter_map { it["id"].presence&.to_s }).values # the choices a bare name may still be
    cleaned = list.map do |given|
      name = given["name"].to_s.squish
      raise Field::Type::Invalid, "Each choice needs a name." if name.empty?
      raise Field::Type::Invalid, "The choice #{name.truncate(40)} is longer than #{NAME_MAXIMUM} characters." if name.length > NAME_MAXIMUM
      raise Field::Type::Invalid, "A choice cannot be named like a choice id (#{name})." if name.match?(ID_FORMAT)

      id = given["id"].presence&.to_s
      raise Field::Type::Invalid, deleted_choice if id && !known.key?(id)
      id ||= free.delete(named(free, name))&.fetch("id")

      color = given["color"].presence
      raise Field::Type::Invalid, "#{color.to_s.truncate(40)} is not a choice color. Use one of #{COLORS.to_sentence(last_word_connector: " or ")}." if color && !color.in?(COLORS)

      color ||= Field::Types::Choices.color(known[id]) if id
      { "id" => id || new_id(known), "name" => name, "color" => color }
    end
    color_new(cleaned)
    raise Field::Type::Invalid, "A field can have at most #{MAXIMUM} choices." if cleaned.size > MAXIMUM

    duplicate = cleaned.group_by { it["name"].downcase }.find { |_, same| same.size > 1 }
    raise Field::Type::Invalid, "There are two choices called #{duplicate.last.first["name"]}." if duplicate
    twice = cleaned.group_by { it["id"] }.values.find { it.size > 1 }
    raise Field::Type::Invalid, "The choice #{twice.first["name"].truncate(40)} is listed twice." if twice

    { "choices" => cleaned }
  end

  # The choice called name, spelled the same or ignoring capitals, however
  # its accents are encoded; nil when there is none.
  def choice_like(name) = named(choices, name.to_s.squish)

  def format(value) = names(value).join(", ")

  # A form names choices by id.
  def input(value) = value

  private
    def choice_list(given)
      given = given.to_unsafe_h if given.respond_to?(:to_unsafe_h)
      given = given.values if given.is_a?(Hash) # form params arrive as { "0" => ... }
      Array(given).filter_map do |choice|
        choice = choice.to_unsafe_h if choice.respond_to?(:to_unsafe_h)
        case choice
        when Hash then choice.stringify_keys.slice("id", "name", "color")
        when String then { "name" => choice } unless choice.strip.empty?
        else raise Field::Type::Invalid, "Each choice is a name, or an id and a name."
        end
      end
    end

    # The one of choices with this name: spelled the same first, then
    # ignoring capitals (as choice_named does), whichever way its accents
    # are encoded.
    def named(choices, name)
      nfc = name.unicode_normalize(:nfc)
      choices.find { it["name"].to_s.unicode_normalize(:nfc) == nfc } ||
        choices.find { it["name"].to_s.unicode_normalize(:nfc).casecmp?(nfc) }
    end

    # The choices still without a color take the least used, in list order.
    def color_new(cleaned)
      counts = COLORS.index_with { 0 }
      cleaned.each { counts[it["color"]] += 1 if it["color"] }
      cleaned.each do |choice|
        next if choice["color"]

        choice["color"] = COLORS.min_by { [ counts[it], COLORS.index(it) ] }
        counts[choice["color"]] += 1
      end
    end

    # A new id, unlike any the field has (known: { id => choice }, kept up to date).
    def new_id(known)
      loop do
        id = "opt_#{SecureRandom.alphanumeric(10).downcase}"
        next if known.key?(id)

        known[id] = true
        return id
      end
    end

    def names(ids)
      by_id = choices.to_h { [ it["id"], it["name"] ] }
      Array(ids).filter_map { by_id[it] }
    end

    # The id of the choice a submitted value names: an id only when it has
    # an id's shape and the field has it; otherwise a name, ignoring capitals.
    def choice_id(raw)
      text = raw.to_s.strip
      return nil if text.empty?
      return text if text.match?(ID_FORMAT) && choices.any? { it["id"] == text }
      # No name has an id's shape, so this was a choice someone deleted; never show the id.
      raise Field::Type::Invalid, deleted_choice if text.match?(ID_FORMAT)

      choice_named(text) || invalid("has no choice called #{text.truncate(40)}")
    end

    def deleted_choice = "That choice of #{field.name} was deleted. Choose another."

    def choice_named(text)
      choices.find { it["name"].casecmp?(text.strip) }&.fetch("id")
    end

    # Retyping (and later import and paste) resolves names, never ids.
    def ids_named(text, split:)
      parts = split && !choice_named(text) ? text.split(",") : [ text ]
      parts.filter_map { choice_named(it) unless it.strip.empty? }
    end

    def operand(raw)
      choice_id(raw) || invalid("needs a choice to compare with")
    end
end
