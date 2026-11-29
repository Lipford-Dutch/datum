module Formula
  # The table of functions. A formula can call only what is defined here, by
  # name, through this table.
  module Functions
    # `arity` is a Range of how many values the function takes. `type` is its
    # result type, or a lambda from its values' types to the result type.
    Definition = Data.define(:name, :arity, :type, :body)

    TABLE = {}

    def self.define(name, arity, type: :any, &body)
      TABLE[name] = Definition.new(name:, arity:, type:, body:)
    end

    def self.fetch(name)
      TABLE[name]
    end

    def self.call(node, evaluator)
      TABLE.fetch(node.name).body.call(Args.new(node, evaluator))
    end

    # "1 or 2 values", "at least 1 value", "no values".
    def self.describe(arity)
      low = arity.begin
      high = arity.end
      count =
        if high.nil? then "at least #{low}"
        elsif high.zero? then "no"
        elsif low == high then low.to_s
        elsif high == low + 1 then "#{low} or #{high}"
        else "#{low} to #{high}"
        end
      "#{count} #{count == "1" || count == "at least 1" ? "value" : "values"}"
    end

    # The shared type when every type in `types` is the same, otherwise :any.
    def self.same(types)
      types.uniq.size == 1 ? types.first : :any
    end
  end
end
