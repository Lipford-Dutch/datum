module Formula
  # Parses formula text, looks up its fields and functions, and returns a
  # Compiled formula, or raises SyntaxError saying what to fix and where.
  class Compiler
    def initialize(fields)
      @fields = Array(fields)
    end

    def compile(text)
      text = Lexer.readable(text)
      if text.length > MAX_LENGTH
        raise SyntaxError.new("The formula is #{text.length} characters long. The most it can have is #{MAX_LENGTH}.",
          position: MAX_LENGTH + 1, kind: :too_long)
      end
      tokens = Lexer.tokenize(text)
      @fields_at = {}
      tree = resolve(Parser.new(text, tokens).parse)
      Compiled.new(tree:, fields: @fields_at.values.uniq, canonical: Canonical.write(text, tokens, @fields_at),
        result_type: Types.infer(tree))
    end

    private
      def resolve(node)
        case node
        when Nodes::FieldRef
          field = find_field(node.name, node.position)
          @fields_at[node.position] = field
          Nodes::Ref.new(field:, position: node.position)
        when Nodes::Negate then node.with(operand: resolve(node.operand))
        when Nodes::Operation then node.with(operands: node.operands.map { |operand| resolve(operand) })
        when Nodes::Call
          check_call(node)
          node.with(args: node.args.map { |arg| resolve(arg) })
        else node
        end
      end

      # The field a name means: the one with exactly that name, or else the
      # only one with that name in other capitals.
      def find_field(written, position)
        name = written.strip
        exact = @fields.select { |field| field.name.to_s.strip == name }
        return exact.first if exact.size == 1
        if exact.size > 1
          refuse(position, :ambiguous_field, "There are #{exact.size} fields called #{name}, so {#{name}} at position " \
            "#{position} could mean any of them. Rename one of them.")
        end
        folded = @fields.select { |field| field.name.to_s.strip.casecmp?(name) }
        return folded.first if folded.size == 1
        if folded.size > 1
          refuse(position, :ambiguous_field, "{#{name}} at position #{position} could mean #{names(folded)}. " \
            "Write the name with the same capitals as the field.")
        end
        if name == Canonical::DELETED
          refuse(position, :deleted_field, "{#{name}} at position #{position} is a field that was deleted. " \
            "Use another field or take it out.")
        end
        refuse(position, :unknown_field, "There is no field called {#{name}} at position #{position}. Check the spelling.")
      end

      def check_call(node)
        definition = Functions.fetch(node.name)
        if definition.nil?
          refuse(node.position, :unknown_function, "There is no function called #{node.name} at position " \
            "#{node.position}. Check the spelling against the list of functions.")
        end
        return if definition.arity.cover?(node.args.size)
        refuse(node.position, :arguments, "#{node.name} at position #{node.position} needs " \
          "#{Functions.describe(definition.arity)}, not #{node.args.size}.")
      end

      def names(fields)
        list = fields.map { |field| field.name.to_s.strip }
        "#{list[0..-2].join(", ")} or #{list.last}"
      end

      def refuse(position, kind, message)
        raise SyntaxError.new(message, position:, kind:)
      end
  end
end
