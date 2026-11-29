# A percentage, stored as the number shown: 50 means 50%.
class Field::Types::Percent < Field::Types::Number
  def format(value) = value.nil? ? "" : "#{super}%"

  private
    def example = "12.5 or 12.5%"

    def unwrap(text) = text.delete_suffix("%").rstrip
end
