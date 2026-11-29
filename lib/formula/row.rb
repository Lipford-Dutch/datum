module Formula
  # Works out the formula fields of one row in dependency order, so each
  # formula reads the fresh values (or errors) of the formulas before it.
  module Row
    def self.evaluate(values, formulas, changed:, now:)
      graph = Graph.new(formulas)
      ids = changed.nil? ? graph.order : graph.affected_by(changed)
      current = (values || {}).dup
      ids.each_with_object({}) do |id, results|
        results[id] = current[id] = formulas.fetch(id).evaluate(current, now:)
      end
    end
  end
end
