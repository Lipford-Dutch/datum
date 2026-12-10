module Formula
  module Functions
    # CONCAT, LEN, LOWER, UPPER, TRIM, LEFT, RIGHT and MID. Blank text is
    # empty text.
    module Text
      Functions.define("CONCAT", 1.., type: :text) do |args|
        Values.join((0...args.size).lazy.map { |index| Values.to_text(args.raw(index)) })
      end

      Functions.define("LEN", 1..1, type: :number) do |args|
        BigDecimal(args.text(0).to_s.length)
      end

      Functions.define("LOWER", 1..1, type: :text) do |args|
        args.text(0)&.downcase
      end

      Functions.define("UPPER", 1..1, type: :text) do |args|
        args.text(0)&.upcase
      end

      # Removes spaces at the start and end, and turns each run of spaces inside into one.
      Functions.define("TRIM", 1..1, type: :text) do |args|
        args.text(0)&.strip&.gsub(/ {2,}/, " ")
      end

      Functions.define("LEFT", 1..2, type: :text) do |args|
        text = args.text(0)
        count = Text.count(args, 1)
        text[0, [ count, text.length ].min] unless text.nil? || count.nil?
      end

      Functions.define("RIGHT", 1..2, type: :text) do |args|
        text = args.text(0)
        count = Text.count(args, 1)
        text[text.length - [ count, text.length ].min, text.length] unless text.nil? || count.nil?
      end

      # MID(text, start, count): `count` characters from character `start`, counting from 1.
      Functions.define("MID", 3..3, type: :text) do |args|
        text = args.text(0)
        start = args.whole(1, "for where to start")
        if start && start < 1
          args.fail!(:argument, "MID needs a start of 1 or more, not #{start}.")
        end
        count = Text.count(args, 2)
        text[[ start - 1, text.length ].min, [ count, text.length ].min] unless text.nil? || start.nil? || count.nil?
      end

      # How many characters to take: a whole number, 0 or more. 1 when left out.
      def self.count(args, index)
        return 1 if index >= args.size
        count = args.whole(index, "of characters")
        if count&.negative?
          args.fail!(:argument, "#{args.name} needs 0 or more characters, not #{count}.")
        end
        count
      end
    end
  end
end
