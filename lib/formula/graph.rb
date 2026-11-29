module Formula
  # What depends on what among a table's formula fields. `formulas` maps each
  # formula field's id to its Compiled formula. Raises LoopError when formulas
  # read each other in a loop.
  class Graph
    # The formula field ids, each after every formula it reads.
    attr_reader :order

    def initialize(formulas)
      @formulas = formulas
      @readers = Hash.new { |hash, id| hash[id] = [] }
      formulas.each { |id, compiled| compiled.dependencies.each { |field| @readers[field] << id } }
      @order = sort
    end

    # The formula fields to recalculate when the fields in `changed` change,
    # directly or through other formulas, in the order to recalculate them.
    # A changed formula field is itself included.
    def affected_by(changed)
      reached = {}
      queue = Array(changed).select { |id| @formulas.key?(id) }
      queue += Array(changed).flat_map { |id| @readers.fetch(id, []) }
      until queue.empty?
        id = queue.shift
        next if reached[id]
        reached[id] = true
        queue.concat(@readers.fetch(id, []))
      end
      @order.select { |id| reached[id] }
    end

    private
      def sort
        state = {}
        order = []
        @formulas.each_key { |id| visit(id, state, order, []) }
        order
      end

      def visit(id, state, order, path)
        return if state[id] == :done
        loop!(path[path.index(id)..]) if state[id] == :visiting
        state[id] = :visiting
        path.push(id)
        @formulas.fetch(id).dependencies.each { |field| visit(field, state, order, path) if @formulas.key?(field) }
        path.pop
        state[id] = :done
        order << id
      end

      def loop!(ids)
        names = ids.map { |id| name_of(id) }
        message =
          if ids.size == 1
            "#{names.first} reads itself. A formula cannot use its own field."
          else
            steps = names.each_with_index.map { |name, index| "#{name} reads #{names[(index + 1) % names.size]}" }
            "These formulas read each other in a loop: #{steps[0..-2].join(", ")} and #{steps.last}. " \
              "Change one of them to break the loop."
          end
        raise LoopError.new(message, fields: ids)
      end

      def name_of(id)
        @formulas.each_value do |compiled|
          name = compiled.field_name(id)
          return name.to_s if name
        end
        id.to_s
      end
  end
end
