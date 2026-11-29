module Formula
  # What + - * / & and the comparisons do. Each operator is looked up in a
  # fixed table; nothing is called by a name taken from the formula.
  module Operators
    ARITHMETIC = {
      "+" => ->(a, b) { a + b },
      "-" => ->(a, b) { a - b },
      "*" => ->(a, b) { a * b },
      "/" => ->(a, b) { Values.divide(a, b) }
    }.freeze

    COMPARISONS = {
      "=" => ->(order) { order.zero? },
      "!=" => ->(order) { !order.zero? },
      "<" => ->(order) { order.negative? },
      "<=" => ->(order) { order <= 0 },
      ">" => ->(order) { order.positive? },
      ">=" => ->(order) { order >= 0 }
    }.freeze

    module_function

    # `left_from` and `right_from` say where each value came from, for messages.
    def apply(operator, left, left_from, right, right_from)
      if operator == "&"
        Values.to_text(Values.scalar(left, left_from)) + Values.to_text(Values.scalar(right, right_from))
      elsif ARITHMETIC.key?(operator)
        arithmetic(operator, left, left_from, right, right_from)
      else
        compare(operator, left, left_from, right, right_from)
      end
    end

    def arithmetic(operator, left, left_from, right, right_from)
      a = number(left, left_from)
      b = number(right, right_from)
      return nil if a.nil? || b.nil?
      if operator == "/" && b.zero?
        detail = right_from.is_a?(Nodes::Ref) ? ": #{Label.of(right_from)} is 0" : ""
        Values.fail!(:divide_by_zero, "Cannot divide by zero#{detail}.")
      end
      Values.clean(ARITHMETIC.fetch(operator).call(a, b))
    end

    def number(value, from)
      value = Values.scalar(value, from)
      if value.is_a?(Date) || value.is_a?(Time)
        Values.fail!(:type, "#{Label.sentence(from)} is #{Values::NAMES.fetch(Values.type_of(value))}, " \
          "not a number. Use DATEADD or DATEDIF to work with dates.")
      end
      Values.expect(value, from, :number)
    end

    def compare(operator, left, left_from, right, right_from)
      a = Values.scalar(left, left_from)
      b = Values.scalar(right, right_from)
      return nil if a.nil? || b.nil?
      COMPARISONS.fetch(operator).call(order(operator, a, left_from, b, right_from))
    end

    # Whether two values are equal by the rules of =. Blank equals nothing.
    def equal?(a, a_from, b, b_from)
      a = Values.scalar(a, a_from)
      b = Values.scalar(b, b_from)
      return false if a.nil? || b.nil?
      order("=", a, a_from, b, b_from).zero?
    end

    # -1, 0 or 1. Text compares without regard to capitals.
    def order(operator, a, a_from, b, b_from)
      kind = Values.type_of(a)
      unless kind == Values.type_of(b)
        Values.fail!(:type, "#{Label.sentence(a_from)} is #{Values::NAMES.fetch(kind)} and #{Label.of(b_from)} is " \
          "#{Values::NAMES.fetch(Values.type_of(b))}, so they cannot be compared.")
      end
      case kind
      when :text then a.downcase(:fold) <=> b.downcase(:fold)
      when :boolean
        unless %w[= !=].include?(operator)
          Values.fail!(:type, "TRUE and FALSE can only be compared with = or !=, not #{operator}.")
        end
        a == b ? 0 : 1
      else a <=> b
      end
    end
  end
end
