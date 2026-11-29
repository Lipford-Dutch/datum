module Formula
  module Functions
    # SUM, AVERAGE, MIN, MAX, COUNT, ROUND, ROUNDUP, ROUNDDOWN and ABS. The
    # first five take lists and skip blanks.
    module Numbers
      # The most places ROUND and friends will round to, either side of the point.
      MAX_PLACES = 100

      # How each rounding function breaks ties: away from zero, always up
      # (away from zero) or always down (towards zero).
      ROUNDING = { "ROUND" => :half_up, "ROUNDUP" => :up, "ROUNDDOWN" => :down }.freeze

      Functions.define("SUM", 1.., type: :number) do |args|
        Numbers.numbers(args).sum(BigDecimal(0))
      end

      Functions.define("AVERAGE", 1.., type: :number) do |args|
        numbers = Numbers.numbers(args)
        Values.clean(Values.divide(numbers.sum(BigDecimal(0)), BigDecimal(numbers.size))) unless numbers.empty?
      end

      Functions.define("MIN", 1.., type: ->(types) { Numbers.ordered_type(types) }) do |args|
        Numbers.ordered(args).min
      end

      Functions.define("MAX", 1.., type: ->(types) { Numbers.ordered_type(types) }) do |args|
        Numbers.ordered(args).max
      end

      Functions.define("COUNT", 1.., type: :number) do |args|
        BigDecimal(args.items.size)
      end

      ROUNDING.each do |name, mode|
        Functions.define(name, 1..2, type: :number) do |args|
          number = args.number(0)
          places = args.size == 2 ? args.whole(1, "of places") : 0
          if places && places.abs > MAX_PLACES
            args.fail!(:argument, "#{name} can round to at most #{MAX_PLACES} places, not #{places}.")
          end
          Values.clean(number.round(places, mode)) unless number.nil? || places.nil?
        end
      end

      Functions.define("ABS", 1..1, type: :number) do |args|
        args.number(0)&.abs
      end

      # The numbers among a call's values; anything else is an error.
      def self.numbers(args)
        args.items.map do |value, from, in_list|
          next value if value.is_a?(BigDecimal)
          Values.type_error(value, from, "a number", in_list:)
        end
      end

      # Values that MIN and MAX can order: all numbers, all dates, or all
      # dates and times.
      def self.ordered(args)
        items = args.items
        kind = items.empty? ? nil : Values.type_of(items.first.first)
        orderable = %i[number date datetime].include?(kind)
        items.map do |value, from, in_list|
          next value if orderable && Values.type_of(value) == kind
          Values.type_error(value, from, orderable ? Values::NAMES.fetch(kind) : "a number or a date", in_list:)
        end
      end

      def self.ordered_type(types)
        type = Functions.same(types)
        %i[number date datetime].include?(type) ? type : :any
      end
    end
  end
end
