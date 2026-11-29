module Formula
  # What a function sees of its call: each value, worked out only when asked
  # for, and read by the value rules with messages that name where it came from.
  class Args
    attr_reader :name

    def initialize(call, evaluator)
      @call = call
      @name = call.name
      @evaluator = evaluator
    end

    def size
      @call.args.size
    end

    def now
      @evaluator.now
    end

    # Where value `index` came from, for messages.
    def from(index)
      @call.args[index]
    end

    # Value `index` as it is; a list stays a list.
    def raw(index)
      @evaluator.value(@call.args[index])
    end

    def scalar(index)
      Values.scalar(raw(index), from(index))
    end

    def number(index)
      Values.expect(raw(index), from(index), :number)
    end

    def text(index)
      Values.expect(raw(index), from(index), :text)
    end

    # TRUE or FALSE; blank counts as FALSE.
    def condition(index)
      Values.expect(raw(index), from(index), :boolean) || false
    end

    # A date or a date and time, or nil.
    def date(index)
      value = scalar(index)
      return value if value.nil? || value.is_a?(Date) || value.is_a?(Time)
      Values.type_error(value, from(index), "a date")
    end

    # A whole number as an Integer, or nil. `what` finishes "needs a whole number ...".
    def whole(index, what)
      number = number(index)
      return nil if number.nil?
      return number.to_i if number.frac.zero?
      fail!(:argument, "#{name} needs a whole number #{what}, not #{Values.to_text(number)}.")
    end

    # Every value that is not blank, with lists opened up: [[value, from, in_list]].
    def items
      (0...size).flat_map do |index|
        value = raw(index)
        if value.is_a?(Array)
          value.compact.map { |item| [ item, from(index), true ] }
        else
          value.nil? ? [] : [ [ value, from(index), false ] ]
        end
      end
    end

    def fail!(kind, message)
      Values.fail!(kind, message)
    end
  end
end
