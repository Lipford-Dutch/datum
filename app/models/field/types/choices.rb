# What single and multi select share: the choices, kept in the field's
# options with a stable id each ("c1", "c2" and on: never reused), so rows
# store ids and renaming a choice touches no row.
module Field::Types::Choices
  extend ActiveSupport::Concern

  MAXIMUM = 200
  NAME_MAXIMUM = 100
  ID_FORMAT = /\Ac[0-9]+\z/

  class_methods do
    def option_specs = [ { name: "choices", label: "Choices", kind: :choices, default: [] } ]
  end

  def choices = Array(options["choices"])

  def public_options = options.except("next_choice")

  # Choices submitted as names, or { "id", "name" } to keep or rename one.
  # A new name gets the next id; an id the field does not have is refused.
  def clean_options(raw, current: {})
    raw = (raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h).stringify_keys
    return current.slice("choices", "next_choice").reverse_merge("choices" => [], "next_choice" => 1) unless raw.key?("choices")

    known = Array(current["choices"]).index_by { it["id"] }
    next_id = current.fetch("next_choice", known.size + 1).to_i
    cleaned = choice_list(raw["choices"]).map do |given|
      name = given["name"].to_s.squish
      raise Field::Type::Invalid, "Each choice needs a name." if name.empty?
      raise Field::Type::Invalid, "The choice #{name.truncate(40)} is longer than #{NAME_MAXIMUM} characters." if name.length > NAME_MAXIMUM

      id = given["id"].presence
      raise Field::Type::Invalid, "#{field.name} has no choice with the id #{id}." if id && !known.key?(id)

      unless id
        id = "c#{next_id}"
        next_id += 1
      end
      { "id" => id, "name" => name }
    end
    raise Field::Type::Invalid, "A field can have at most #{MAXIMUM} choices." if cleaned.size > MAXIMUM

    duplicate = cleaned.group_by { it["name"].downcase }.find { |_, same| same.size > 1 }
    raise Field::Type::Invalid, "There are two choices called #{duplicate.last.first["name"]}." if duplicate

    { "choices" => cleaned, "next_choice" => next_id }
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
        end
      end
    end

    def names(ids)
      by_id = choices.to_h { [ it["id"], it["name"] ] }
      Array(ids).filter_map { by_id[it] }
    end

    # The id of the choice a submitted value names: its id, or its name ignoring capitals.
    def choice_id(raw)
      text = raw.to_s.strip
      return nil if text.empty?

      choice = choices.find { it["id"] == text } || choices.find { it["name"].casecmp?(text) }
      choice ? choice["id"] : invalid("has no choice called #{text.truncate(40)}")
    end

    def operand(raw)
      choice_id(raw) || invalid("needs a choice to compare with")
    end
end
