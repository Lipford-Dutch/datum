module Formula
  # How an error message names the value it is about: a field by its current
  # name, anything else by what it is and where it is.
  module Label
    def self.of(from)
      case from
      when Nodes::Ref then from.field.name.to_s
      when Nodes::Literal then literal(from.value)
      when Nodes::Call then "the result of #{from.name} at position #{from.position}"
      when Nodes::Negate then "the value after the - at position #{from.position}"
      when Nodes::Operation then operator(from.operators.first)
      when Token then operator(from)
      else "a value"
      end
    end

    # The label at the start of a sentence.
    def self.sentence(from)
      label = of(from)
      from.is_a?(Nodes::Ref) ? label : label.sub(/\Athe /, "The ")
    end

    def self.literal(value)
      case value
      when String then "the text \"#{value.length > 30 ? "#{value[0, 27]}..." : value}\""
      when BigDecimal then "the number #{Values.to_text(value)}"
      else Values.to_text(value)
      end
    end

    def self.operator(token)
      "the result of the #{token.value} at position #{token.position}"
    end
  end
end
