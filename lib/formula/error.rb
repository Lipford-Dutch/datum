module Formula
  # The value of a formula that could not be worked out for a row. The cell
  # shows "Error"; `message` says what is wrong in a sentence.
  class Error
    attr_reader :kind, :message, :root

    # `root` is the first error's own sentence, kept when one formula's error
    # flows into another so the message does not grow with each step.
    def initialize(kind, message, root: message)
      @kind = kind
      @message = message
      @root = root
    end

    def ==(other)
      other.is_a?(Error) && kind == other.kind && message == other.message
    end
    alias_method :eql?, :==

    def hash
      [ kind, message ].hash
    end

    def to_s
      "Error"
    end

    def inspect
      "#<Formula::Error #{kind}: #{message}>"
    end
  end
end
