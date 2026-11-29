module Formula
  # The syntax tree. Positions count characters from 1.
  module Nodes
    # A number (BigDecimal), text, TRUE or FALSE written in the formula.
    Literal = Data.define(:value, :position)
    # A field as written, before its name is looked up.
    FieldRef = Data.define(:name, :position)
    # A field after its name is looked up.
    Ref = Data.define(:field, :position)
    # A minus sign in front of a value.
    Negate = Data.define(:operand, :position)
    # Values joined by operators of one precedence level, worked out left to
    # right. `operators` holds one Token fewer than `operands` holds nodes.
    Operation = Data.define(:operators, :operands)
    # A function call. `name` is in capitals.
    Call = Data.define(:name, :args, :position)
  end
end
