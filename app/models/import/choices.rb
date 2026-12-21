# The member's choices on an import's preview, checked for their shape
# before anything is read from them (M13): every value is a piece of text,
# columns is an object of column numbers to objects. Anything else raises
# Import::Refused with a sentence, and nothing is stored.
class Import::Choices
  COLUMN_KEYS = %w[name type date_format skip target].freeze

  attr_reader :header, :primary, :name, :columns, :add_choices

  # given: the parameters as sent (nil: no choices). columns: how many the file has.
  def initialize(given, columns:)
    given = plain(given)
    given = {} if given.nil?
    refuse unless given.is_a?(Hash)

    given = given.stringify_keys
    @header = whole(given, "header", 0..Import::HEADER_CHOICES, "Choose one of the first #{Import::HEADER_CHOICES} rows as the header, or none.")
    @primary = whole(given, "primary", 0..(columns - 1), "Choose one of the file's columns as the primary field.")
    @name = text(given, "name")&.squish&.first(Page::TITLE_MAXIMUM)
    @columns = column_choices(given["columns"], columns)
    @add_choices = ActiveModel::Type::Boolean.new.cast(text(given, "add_choices")) if given.key?("add_choices") # B19: appending only
  end

  private
    def plain(value) = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value

    def refuse(sentence = "The choices for this import are not in a shape datum reads. Reload the page and try again.")
      raise Import::Refused, sentence
    end

    def text(given, key)
      return nil unless given.key?(key)

      value = given[key]
      refuse unless value.is_a?(String) || value.is_a?(Numeric)
      value.to_s
    end

    def whole(given, key, range, sentence)
      value = text(given, key) or return nil
      number = Integer(value, 10, exception: false)
      refuse(sentence) unless number && range.cover?(number)
      number
    end

    # { column index => { key => text } } for the columns named.
    def column_choices(given, count)
      given = plain(given)
      return {} if given.nil?
      refuse unless given.is_a?(Hash)

      given.to_h do |index, choice|
        number = Integer(index.to_s, 10, exception: false)
        refuse unless number&.between?(0, count - 1)

        choice = plain(choice)
        refuse unless choice.is_a?(Hash)

        choice = choice.stringify_keys.slice(*COLUMN_KEYS)
        refuse unless choice.values.all? { it.is_a?(String) }
        [ number, choice ]
      end
    end
end
