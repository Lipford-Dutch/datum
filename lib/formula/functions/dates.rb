module Formula
  module Functions
    # TODAY, NOW, DATEADD, DATEDIF, YEAR, MONTH, DAY and WEEKDAY. Dates are
    # Date; dates and times are Time. TODAY and NOW read the `now:` given to evaluate.
    module Dates
      UNITS = {
        "day" => :days, "days" => :days, "week" => :weeks, "weeks" => :weeks,
        "month" => :months, "months" => :months, "year" => :years, "years" => :years
      }.freeze

      # DATEADD refuses to move a date by more than this many units.
      MAX_STEP = 10_000_000

      Functions.define("TODAY", 0..0, type: :date) do |args|
        args.now.to_date
      end

      Functions.define("NOW", 0..0, type: :datetime) do |args|
        args.now
      end

      # DATEADD(date, count, unit). Adding months or years keeps the day of the
      # month, or the month's last day when the month is shorter.
      Functions.define("DATEADD", 3..3, type: ->(types) { %i[date datetime].include?(types[0]) ? types[0] : :any }) do |args|
        date = args.date(0)
        count = args.whole(1, "to add")
        unit = Dates.unit(args, 2)
        unless date.nil? || count.nil? || unit.nil?
          Dates.out_of_range(args) if count.abs > MAX_STEP
          Dates.shift(args, date, count, unit)
        end
      end

      # DATEDIF(from, to, unit): whole units from the first date to the second,
      # below zero when the second is earlier.
      Functions.define("DATEDIF", 3..3, type: :number) do |args|
        from = args.date(0)
        to = args.date(1)
        unit = Dates.unit(args, 2)
        unless from.nil? || to.nil? || unit.nil?
          if from.class != to.class
            Values.type_error(to, args.from(1), Values::NAMES.fetch(Values.type_of(from)))
          end
          BigDecimal(Dates.difference(from, to, unit))
        end
      end

      Functions.define("YEAR", 1..1, type: :number) { |args| args.date(0)&.then { |date| BigDecimal(date.year) } }
      Functions.define("MONTH", 1..1, type: :number) { |args| args.date(0)&.then { |date| BigDecimal(date.month) } }
      Functions.define("DAY", 1..1, type: :number) { |args| args.date(0)&.then { |date| BigDecimal(date.day) } }

      # 1 for Monday to 7 for Sunday.
      Functions.define("WEEKDAY", 1..1, type: :number) { |args| args.date(0)&.then { |date| BigDecimal(date.to_date.cwday) } }

      def self.unit(args, index)
        text = args.text(index)
        return nil if text.nil?
        UNITS.fetch(text.strip.downcase) do
          args.fail!(:argument, "#{args.name} needs a unit of \"days\", \"weeks\", \"months\" or \"years\", not \"#{text}\".")
        end
      end

      def self.shift(args, value, count, unit)
        date = value.is_a?(Time) ? value.to_date : value
        date =
          case unit
          when :days then date + count
          when :weeks then date + count * 7
          when :months then date >> count
          when :years then date >> count * 12
          end
        out_of_range(args) unless (1..9999).cover?(date.year)
        return date unless value.is_a?(Time)
        seconds = value.sec + value.subsec
        if value.utc?
          Time.utc(date.year, date.month, date.day, value.hour, value.min, seconds)
        else
          Time.new(date.year, date.month, date.day, value.hour, value.min, seconds, value.utc_offset)
        end
      end

      def self.out_of_range(args)
        args.fail!(:range, "#{args.name} would give a date outside the years 1 to 9999.")
      end

      def self.difference(from, to, unit)
        days = from.is_a?(Time) ? ((to - from) / 86_400).truncate : (to - from).to_i
        case unit
        when :days then days
        when :weeks then (days.abs / 7) * (days <=> 0)
        when :months then months(from.to_date, to.to_date)
        when :years then months(from.to_date, to.to_date).then { |months| (months.abs / 12) * (months <=> 0) }
        end
      end

      # Whole months from one date to another; a shorter month counts as whole
      # on its last day, as DATEADD does.
      def self.months(from, to)
        return -months(to, from) if to < from
        count = (to.year * 12 + to.month) - (from.year * 12 + from.month)
        (from >> count) > to ? count - 1 : count
      end
    end
  end
end
