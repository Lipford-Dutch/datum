module Formula
  # Raised by Graph when formulas read each other in a loop. `fields` holds the
  # ids of the formula fields in the loop, each one reading the next.
  class LoopError < StandardError
    attr_reader :fields

    def initialize(message, fields:)
      super(message)
      @fields = fields
    end
  end
end
