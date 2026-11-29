module Formula
  # Turns tokens into a syntax tree by recursive descent. From loosest to
  # tightest: comparisons, &, + and -, * and /, a leading minus, then values,
  # brackets and function calls.
  class Parser
    LEVELS = [ %w[= != < <= > >=], %w[&], %w[+ -], %w[* /] ].freeze
    STARTS_VALUE = %i[number text field name lparen].freeze

    def initialize(text, tokens)
      @text = text
      @tokens = tokens
      @index = 0
      @depth = 0
      @open = []
    end

    def parse
      if peek.type == :eof
        raise SyntaxError.new("The formula is empty. Write a formula, such as {Qty} * {Price}.", position: 1)
      end
      tree = expression
      leftover(peek) unless peek.type == :eof
      tree
    end

    private
      def peek
        @tokens[@index]
      end

      def advance
        token = @tokens[@index]
        @index += 1
        token
      end

      def expression(level = 0)
        return unary if level == LEVELS.size
        operands = [ expression(level + 1) ]
        operators = []
        while peek.type == :op && LEVELS[level].include?(peek.value)
          operators << advance
          operands << expression(level + 1)
        end
        operators.empty? ? operands.first : Nodes::Operation.new(operators:, operands:)
      end

      def unary
        return primary unless peek.type == :op && peek.value == "-"
        minus = advance
        nested(minus) { Nodes::Negate.new(operand: unary, position: minus.position) }
      end

      def primary
        token = peek
        case token.type
        when :number, :text then Nodes::Literal.new(value: advance.value, position: token.position)
        when :field then Nodes::FieldRef.new(name: advance.value, position: token.position)
        when :name then name_or_call(advance)
        when :lparen then brackets(advance)
        else missing_value(token)
        end
      end

      def name_or_call(name)
        case name.value.upcase
        when "TRUE" then Nodes::Literal.new(value: true, position: name.position)
        when "FALSE" then Nodes::Literal.new(value: false, position: name.position)
        else
          return call(name) if peek.type == :lparen
          fail_at(name, "#{name.value} at position #{name.position} is not a field or a value. " \
            "Put field names in braces, like {#{name.value}}, and put brackets after a function, like #{name.value.upcase}(...).")
        end
      end

      def brackets(open)
        nested(open) do
          @open.push(open)
          tree = expression
          peek.type == :rparen ? advance : leftover(peek)
          @open.pop
          tree
        end
      end

      def call(name)
        nested(name) do
          @open.push(advance)
          args = []
          until peek.type == :rparen && args.empty?
            args << expression
            break if peek.type == :rparen
            peek.type == :comma ? advance : leftover(peek, in_call: true)
          end
          advance
          @open.pop
          Nodes::Call.new(name: name.value.upcase, args:, position: name.position)
        end
      end

      def nested(token)
        @depth += 1
        if @depth > MAX_DEPTH
          raise SyntaxError.new("The formula has too many brackets, functions or minus signs inside each other " \
            "at position #{token.position}. The most it can have is #{MAX_DEPTH} levels.", position: token.position, kind: :too_deep)
        end
        result = yield
        @depth -= 1
        result
      end

      # A token where a value should start.
      def missing_value(token)
        return ends_too_soon if token.type == :eof
        if token.type == :rparen && @open.empty?
          fail_at(token, "There is a ) at position #{token.position} with no matching (.")
        end
        fail_at(token, "There is a #{shown(token)} at position #{token.position} where a value should be.")
      end

      # A token after a complete value that cannot follow it.
      def leftover(token, in_call: false)
        case token.type
        when :eof then ends_too_soon
        when :rparen then fail_at(token, "There is a ) at position #{token.position} with no matching (.")
        when :comma then fail_at(token, "There is a , at position #{token.position} outside a function's brackets.")
        else
          between = in_call ? ", or a , between a function's values" : ""
          fail_at(token, "There is #{shown(token)} at position #{token.position} right after another value. " \
            "Put an operator such as + or & between them#{between}.")
        end
      end

      def ends_too_soon
        if (open = @open.last)
          fail_at(open, "There is a ( at position #{open.position} with no matching ).")
        end
        last = @tokens[@index - 1]
        fail_at(peek, "The formula ends too soon: something is missing after the #{shown(last)} at position #{last.position}.")
      end

      def shown(token)
        text = @text[token.start...token.stop]
        text.length > 30 ? "#{text[0, 27]}..." : text
      end

      def fail_at(token, message)
        raise SyntaxError.new(message, position: token.position)
      end
  end
end
