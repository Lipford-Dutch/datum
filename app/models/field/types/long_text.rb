# Text over several lines.
class Field::Types::LongText < Field::Types::Text
  MAXIMUM = 100_000

  private
    def clean(text) = text.gsub("\r\n", "\n").strip
end
