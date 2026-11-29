# A percentage, stored as the number shown: 50 means 50%.
class Field::Types::Percent < Field::Types::Number
  def format(value) = value.nil? ? "" : "#{super}%"

  private
    def strip(text) = super(text.delete_suffix("%"))
end
