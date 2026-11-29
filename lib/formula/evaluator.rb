module Formula
  # Works out a syntax tree's value for one row. Errors travel as Failure and
  # come back as an Error value; evaluate never raises for bad data.
  class Evaluator
    attr_reader :now

    def initialize(values, now)
      @values = values || {}
      @now = now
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
      result == "" ? nil : result
    end

    private
      def operation(node)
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
