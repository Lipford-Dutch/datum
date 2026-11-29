module Formula
  module Functions
    # IF, AND, OR, NOT, SWITCH, IFERROR and ISBLANK. Blank counts as FALSE.
    module Logic
      Functions.define("IF", 2..3, type: ->(types) { types.size == 3 ? Functions.same(types[1, 2]) : types[1] }) do |args|
        if args.condition(0)
          args.raw(1)
        elsif args.size == 3
          args.raw(2)
        end
      end

      Functions.define("AND", 1.., type: :boolean) do |args|
        (0...args.size).map { |index| args.condition(index) }.all?
      end

      Functions.define("OR", 1.., type: :boolean) do |args|
        (0...args.size).map { |index| args.condition(index) }.any?
      end

      Functions.define("NOT", 1..1, type: :boolean) do |args|
        !args.condition(0)
      end

      # SWITCH(value, match, result, match, result, ..., otherwise)
      Functions.define("SWITCH", 3.., type: ->(types) { Logic.switch_type(types) }) do |args|
        subject = args.scalar(0)
        pairs = (args.size - 1) / 2
        found = (0...pairs).find do |pair|
          match = 1 + pair * 2
          Operators.equal?(subject, args.from(0), args.scalar(match), args.from(match))
        end
        if found
          args.raw(2 + found * 2)
        elsif (args.size - 1).odd?
          args.raw(args.size - 1)
        end
      end

      Functions.define("IFERROR", 2..2, type: ->(types) { Functions.same(types) }) do |args|
        args.raw(0)
      rescue Failure
        args.raw(1)
      end

      Functions.define("ISBLANK", 1..1, type: :boolean) do |args|
        value = args.raw(0)
        value.nil? || value == []
      end

      def self.switch_type(types)
        results = (2...types.size).step(2).map { |index| types[index] }
        results << types.last if (types.size - 1).odd?
        Functions.same(results)
      end
    end
  end
end
