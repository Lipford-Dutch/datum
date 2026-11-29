# A number datum gives each row when it is added: 1, 2, 3 and on, never
# reused. The last number given is kept in the field's options.
class Field::Types::Autonumber < Field::Type
  include Field::Types::System

  def self.operators = %w[= != < <= > >=]

  def public_options = options.except("last")

  private
    def operand(raw)
      number = Integer(raw.to_s.strip, 10)
    rescue ArgumentError
      invalid "needs a whole number to compare with"
    else
      number
    end
end
