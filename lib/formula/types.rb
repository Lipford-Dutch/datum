module Formula
  # Works out a formula's result type from its tree, as far as it can.
  module Types
    def self.infer(node)
      case node
      when Nodes::Literal then Values.type_of(node.value)
      when Nodes::Ref then node.field.value_type
      when Nodes::Negate then :number
      when Nodes::Operation then operation(node.operators.first.value)
      when Nodes::Call then call(node)
      else :any
      end
    end

    def self.operation(operator)
      case operator
      when "&" then :text
      when "+", "-", "*", "/" then :number
      else :boolean
      end
    end

    def self.call(node)
      type = Functions.fetch(node.name).type
      type.is_a?(Proc) ? type.call(node.args.map { |arg| infer(arg) }) : type
    end
  end
end
