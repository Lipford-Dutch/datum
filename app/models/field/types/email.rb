# An email address.
class Field::Types::Email < Field::Types::Text
  MAXIMUM = 254
  FORMAT = /\A[^@\s]+@[^@\s]+\.[^@\s.]+\z/

  private
    def checked(text)
      text.match?(FORMAT) ? text : invalid("must be an email address, like sam@example.com")
    end
end
