# A phone number: digits with spaces, brackets, dots, dashes, a leading +
# and an extension ("x 12" or "ext. 12").
class Field::Types::Phone < Field::Types::Text
  MAXIMUM = 40
  FORMAT = /\A\+?[0-9][0-9 ().-]*(\s*(x|ext\.?)\s*[0-9]+)?\z/i

  private
    def checked(text)
      return text if text.match?(FORMAT) && text.count("0-9") >= 3

      invalid "must be a phone number, like +1 407 555 0100"
    end
end
