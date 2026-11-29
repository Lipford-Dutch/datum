# One line of text. The primary field is text, and its value is the row's
# title, so it is held to the title's length.
class Field::Types::Text < Field::Type
  MAXIMUM = 10_000

  def self.operators = %w[contains does_not_contain is is_not is_empty is_not_empty]

  def cast(raw, row: nil)
    return nil if raw.nil?
    invalid "must be text" unless raw.is_a?(String) || raw.is_a?(Numeric)

    text = clean(raw.to_s)
    return nil if text.empty?
    invalid "is longer than #{maximum} characters" if text.length > maximum

    checked(text)
  end

  # Capitals are ignored when sorting and comparing.
  def sort_sql = "#{sql} COLLATE NOCASE"

  def filter_sql(op, raw)
    case op
    when "contains" then [ "instr(lower(#{sql}), lower(?)) > 0", operand(raw) ]
    when "does_not_contain" then [ "(#{sql} IS NULL OR instr(lower(#{sql}), lower(?)) = 0)", operand(raw) ]
    when "is" then [ "lower(#{sql}) = lower(?)", operand(raw) ]
    when "is_not" then [ "(#{sql} IS NULL OR lower(#{sql}) != lower(?))", operand(raw) ]
    else super
    end
  end

  private
    def maximum = field.primary? ? Page::TITLE_MAXIMUM : self.class::MAXIMUM

    # One line: line breaks become spaces.
    def clean(text) = text.gsub(/[\r\n]+/, " ").strip

    # Subclasses check the text's form here.
    def checked(text) = text

    # Filters compare with any text, not only a valid value.
    def operand(raw)
      text = raw.to_s.strip
      invalid "needs a value to compare with" if text.empty?
      text
    end
end
