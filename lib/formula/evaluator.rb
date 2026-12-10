module Formula
  # Works out a syntax tree's value for one row. Errors travel as Failure and
  # come back as an Error value; evaluate never raises for bad data.
  class Evaluator
    attr_reader :now

    def initialize(values, now)
      @values = values || {}
      @now = now
      @work = 0
    end

    def run(tree)
      output(value(tree))
    rescue Failure => failure
      failure.error
    rescue StandardError
      Error.new(:internal, "This formula could not be worked out for this row.")
    end

    # A node's value. Empty text is blank.
    def value(node)
      result =
        case node
        when Nodes::Literal then node.value
        when Nodes::Ref then Values.input(@values[node.field.id], node.field.name)
        when Nodes::Negate then Operators.number(value(node.operand), node.operand)&.then { |number| Values.clean(-number) }
        when Nodes::Operation then operation(node)
        when Nodes::Call then Functions.call(node, self)
        end
      spend(result)
      result == "" ? nil : result
    end

    private
      # Refuses a formula that has done MAX_WORK. Once past it, every later
      # step is refused too, so an IFERROR cannot go on with the work.
      def spend(result)
        @work += 1 + size_of(result)
        Values.fail!(:too_much, "This formula reads or makes too much to work out for one row.") if @work > MAX_WORK
      end

      def size_of(result)
        case result
        when String then result.length
        when Array then result.sum { |item| 1 + size_of(item) }
        else 0
        end
      end

      # A chain of & is joined once, not two at a time. (The parser gives &
      # a level of its own, so a chain with one & is all &.)
      def joined(node)
        Values.join(node.operands.lazy.map { |operand| Values.to_text(Values.scalar(value(operand), operand)) })
      end

      def operation(node)
        return joined(node) if node.operators.first.value == "&"

        result = value(node.operands.first)
        from = node.operands.first
        node.operators.each_with_index do |operator, index|
          right = node.operands[index + 1]
          result = Operators.apply(operator.value, result, from, value(right), right)
          result = nil if result == ""
          from = operator
        end
        result
      end

      def output(result)
        case result
        when BigDecimal then Values.clean(result)
        when Array then result.compact
        else result
        end
      end
  end
end
