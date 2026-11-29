module Formula
  # Raised when formula text is refused: it does not parse, reads a field or
  # calls a function that does not exist, or gives a function the wrong number
  # of values. `position` counts characters from 1.
  class SyntaxError < StandardError
    attr_reader :kind, :position

    def initialize(message, position:, kind: :syntax)
      super(message)
      @kind = kind
      @position = position
    end
  end
end
