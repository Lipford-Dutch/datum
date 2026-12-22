module Formula
  # Changes the text values written in a formula, guided by its syntax tree,
  # after choices of the field named `reading` (its name as written in the
  # braces, or its id in stored text) are renamed: a text value that equals
  # a key of `renames`, ignoring capitals as = compares text, becomes that
  # key's value only where it is compared directly with the field itself
  # ({Stage} = "Open", "Open" != {Stage}, or a case of SWITCH({Stage}, ...)).
  # A text compared with something worked out from the field
  # (MID({Stage}, 1, 4) = "Open"), or standing anywhere else, stays exactly
  # as written, and so does every other part of the text (#126).
  module Rewrite
    # text: the new formula text, or nil when nothing changes. check: the
    # formula reads the field in some other way, or keeps an old name the
    # rewrite left alone, so what it works out may change with the rename.
    Plan = Data.define(:text, :check)

    COMPARED = %w[= !=].freeze

    # The Plan for a formula that reads the field, or nil for one that does
    # not (or when no name changes). Raises SyntaxError when the formula
    # cannot be read.
    def self.choices(formula, renames, reading:)
      renames = renames.to_h { |from, to| [ fold(from), to ] }.reject { |from, to| from == fold(to) }
      return nil if renames.empty?

      text = Lexer.readable(formula)
      tokens = Lexer.tokenize(text)
      tree = Parser.new(text, tokens).parse
      nodes = walk(tree)
      field = ->(node) { node.is_a?(Nodes::FieldRef) && node.name == reading.to_s }
      return nil unless nodes.any?(&field)

      direct, cases = compared(tree, field)
      changed = cases.filter_map { |node| [ node.position, renames[fold(node.value)] ] if renames.key?(fold(node.value)) }.to_h
      left = nodes.any? { |node| text?(node) && renames.key?(fold(node.value)) && !changed.key?(node.position) }
      other = nodes.any? { |node| field.(node) && !direct.include?(node.position) }
      Plan.new(text: changed.empty? ? nil : replace(text, tokens, changed), check: left || other)
    end

    # The new formula text, or nil when nothing changes (see choices).
    def self.texts(formula, renames, reading:) = choices(formula, renames, reading:)&.text

    # [positions of the field's references compared directly with a text,
    # the text literals they are compared with], over the whole tree.
    def self.compared(tree, field)
      direct = Set.new
      cases = []
      each_node(tree) do |node|
        case node
        when Nodes::Operation
          node.operators.each_with_index do |operator, k|
            next unless COMPARED.include?(operator.value)

            pair = node.operands[k, 2]
            ref, literal = pair.find(&field), pair.find { text?(it) }
            next unless ref && literal

            direct << ref.position
            cases << literal
          end
        when Nodes::Call
          next unless node.name == "SWITCH" && field.(node.args.first)

          direct << node.args.first.position
          # SWITCH(value, case, result, case, result, ..., otherwise)
          (1...node.args.size - 1).step(2) { |k| cases << node.args[k] if text?(node.args[k]) }
        end
      end
      [ direct, cases ]
    end

    def self.each_node(node, &block)
      yield node
      case node
      when Nodes::Negate then each_node(node.operand, &block)
      when Nodes::Operation then node.operands.each { each_node(it, &block) }
      when Nodes::Call then node.args.each { each_node(it, &block) }
      end
    end

    def self.walk(node)
      [].tap { |nodes| each_node(node) { nodes << it } }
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
