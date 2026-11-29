module Formula
  # A formula that has been checked against a table's fields.
  class Compiled
    # `dependencies`: ids of the fields it reads, in the order they first appear.
    # `result_type`: :number, :text, :boolean, :date, :datetime, :list or :any.
    # `canonical`: the text with field ids in place of names, for storing.
    attr_reader :dependencies, :result_type, :canonical

    def initialize(tree:, fields:, canonical:, result_type:)
      @tree = tree
      @fields = fields.freeze
      @dependencies = fields.map(&:id).freeze
      @canonical = canonical.freeze
      @result_type = result_type
    end

    # The formula's value for a row: a value, nil for blank, or a Formula::Error.
    # `values` maps field ids to the row's values.
    def evaluate(values, now: Time.now)
      Evaluator.new(values, now).run(@tree)
    end

    # The name, at compile time, of a field this formula reads.
    def field_name(id)
      @fields.find { |field| field.id == id }&.name
    end

    def inspect
      "#<Formula::Compiled #{canonical}>"
    end
  end
end
