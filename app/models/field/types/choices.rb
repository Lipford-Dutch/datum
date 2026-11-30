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

  class_methods do
    def option_specs = [ { name: "choices", label: "Choices", kind: :choices, default: [] } ]
  end

  def choices = Array(options["choices"])

  # Choices submitted as names, or { "id", "name" } to keep or rename one.
  # A new name gets a new id; an id the field does not have is refused.
  def clean_options(raw, current: {})
    raw = options_hash(raw)
    return { "choices" => Array(current["choices"]) } unless raw.key?("choices")

    known = Array(current["choices"]).index_by { it["id"] }
    cleaned = choice_list(raw["choices"]).map do |given|
      name = given["name"].to_s.squish
      raise Field::Type::Invalid, "Each choice needs a name." if name.empty?
      raise Field::Type::Invalid, "The choice #{name.truncate(40)} is longer than #{NAME_MAXIMUM} characters." if name.length > NAME_MAXIMUM
      raise Field::Type::Invalid, "A choice cannot be named like a choice id (#{name})." if name.match?(ID_FORMAT)

      id = given["id"].presence&.to_s
      raise Field::Type::Invalid, deleted_choice if id && !known.key?(id)

      { "id" => id || new_id(known), "name" => name }
    end
    raise Field::Type::Invalid, "A field can have at most #{MAXIMUM} choices." if cleaned.size > MAXIMUM

    duplicate = cleaned.group_by { it["name"].downcase }.find { |_, same| same.size > 1 }
    raise Field::Type::Invalid, "There are two choices called #{duplicate.last.first["name"]}." if duplicate

    { "choices" => cleaned }
  end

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
        when Hash then choice.stringify_keys.slice("id", "name")
        when String then { "name" => choice } unless choice.strip.empty?
        else raise Field::Type::Invalid, "Each choice is a name, or an id and a name."
        end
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
