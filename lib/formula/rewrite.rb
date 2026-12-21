module Formula
  # Changes the text values written in a formula, guided by its syntax tree:
  # in a formula that reads the field named `reading` (its name as written in
  # the braces, or its id in stored text), each text value that equals a key
  # of `renames`, ignoring capitals as = compares text, becomes that key's
  # value. A text value in a formula that does not read the field, a field
  # name and anything else in the text stay exactly as written.
  module Rewrite
    # The new formula text, or nil when nothing changes. Raises SyntaxError
    # when the formula cannot be read.
    def self.texts(formula, renames, reading:)
      renames = renames.to_h { |from, to| [ fold(from), to ] }.reject { |from, to| from == fold(to) }
      return nil if renames.empty?

      text = Lexer.readable(formula)
      tokens = Lexer.tokenize(text)
      nodes = walk(Parser.new(text, tokens).parse)
      return nil unless nodes.any? { |node| node.is_a?(Nodes::FieldRef) && node.name == reading.to_s }

      changed = nodes.filter_map { |node| [ node.position, renames[fold(node.value)] ] if text?(node) && renames.key?(fold(node.value)) }.to_h
      return nil if changed.empty?

      replace(text, tokens, changed)
    end

    def self.walk(node)
      case node
      when Nodes::Negate then [ node ] + walk(node.operand)
      when Nodes::Operation then node.operands.flat_map { |operand| walk(operand) }
      when Nodes::Call then [ node ] + node.args.flat_map { |arg| walk(arg) }
      else [ node ]
      end
    end

    def self.text?(node) = node.is_a?(Nodes::Literal) && node.value.is_a?(String)

    def self.fold(text) = text.to_s.downcase(:fold)

    # The text with each text token at a changed position written anew.
    def self.replace(text, tokens, changed)
      result = +""
      last = 0
      tokens.each do |token|
        next unless token.type == :text && changed.key?(token.position)
        result << text[last...token.start] << quote(changed.fetch(token.position))
        last = token.stop
      end
      result << text[last..]
    end

    def self.quote(value)
      "\"#{value.gsub(/["\\]/) { |char| "\\#{char}" }}\""
    end
  end
end
