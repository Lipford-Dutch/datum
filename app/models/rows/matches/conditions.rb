# The SQL half of Find (#101): for each field searched, a condition read
# with the view's rows in one query, so a table of 10,000 rows is not
# formatted cell by cell in Ruby. A condition is either exact (choices and
# people, by the ids whose names hold the term) or a sure first pass (it
# holds for every cell that matches, and maybe some that do not), which
# Rows::Matches::Texts then checks against what the cell shows:
#
# - text kinds, exact: the stored text holds the term, folded (lower case
#   in SQL for ASCII text, Texts.fold through the datum_fold function for
#   the rest);
# - dates without a time, exact: the grid's text ("Feb 8, 2027") or the
#   stored one;
# - numbers: the stored digits hold the term's (its digits, trailing zeros
#   dropped, as a value of 1200 shows 1,200.00);
# - links: a linked row's title passes the text test (Texts reads them for
#   the member);
# - times, files, and lookups, rollups and formulas of other kinds: any value.
#
# A field no value of which could show the term (Texts#possible?) has none.
class Rows::Matches::Conditions
  Condition = Data.define(:field, :sql, :exact)

  NOT_ASCII = "*[^\x01-\x7f]*".freeze
  PLAIN = %w[text long_text url email phone].freeze
  MONTHS = "JanFebMarAprMayJunJulAugSepOctNovDec".freeze
  FOLD = "datum_fold".freeze

  # Makes Texts.fold a function of the database connection, for text that
  # SQLite's lower() does not fold.
  def self.define(connection)
    connection.raw_connection.create_function(FOLD, 1) { |function, text| function.result = text && Rows::Matches::Texts.fold(text) }
  end

  def initialize(texts, term)
    @texts = texts
    @term = term
    @digits = term.delete("^0-9").sub(/0+\z/, "")
  end

  # One Condition for each field worth looking in, in their order.
  def list
    @texts.fields.filter_map do |field|
      sql, exact = condition(field)
      Condition.new(field: field, sql: "coalesce((#{sql}), 0)", exact: exact) if sql
    end
  end

  private
    def condition(field)
      type = field.value_type
      case field.type
      when *PLAIN then [ text(type.sql), true ]
      when "date" then field.options["include_time"] == true ? [ "#{type.sql} IS NOT NULL", false ] : [ day(type.sql), true ]
      when "single_select" then [ one_of(type.sql, chosen(type)), true ]
      when "multi_select" then [ any_of(type.sql, chosen(type)), true ]
      when "person" then [ one_of(type.sql, people), true ]
      when "number", "currency", "percent", "autonumber" then [ number(type.sql), false ]
      when "link" then [ linked(field), false ]
      when "formula", "rollup", "lookup" then [ computed(field), false ]
      else [ "#{type.sql} IS NOT NULL", false ]
      end
    end

    def text(sql)
      value = "CAST(#{sql} AS TEXT)"
      sanitize("instr(CASE WHEN #{value} GLOB ? THEN #{FOLD}(#{value}) ELSE lower(#{value}) END, ?) > 0", NOT_ASCII, @term)
    end

    # The grid's medium date in English, Feb 8, 2027, and the stored 2027-02-08.
    def day(sql)
      month = "substr('#{MONTHS}', CAST(strftime('%m', #{sql}) AS INTEGER) * 3 - 2, 3)"
      shown = "lower(#{month} || ' ' || CAST(strftime('%d', #{sql}) AS INTEGER) || ', ' || strftime('%Y', #{sql}))"
      sanitize("instr(#{shown}, ?) > 0 OR instr(#{sql}, ?) > 0", @term, @term)
    end

    # A computed value's text as stored (a list is JSON): a first pass only.
    def loose_text(sql)
      value = "CAST(#{sql} AS TEXT)"
      sanitize("instr(lower(#{value}), ?) > 0 OR #{value} GLOB ?", @term, NOT_ASCII)
    end

    def number(sql)
      return "#{sql} IS NOT NULL" if @digits.empty?

      sanitize("instr(replace(replace(CAST(#{sql} AS TEXT), '.', ''), '-', ''), ?) > 0", @digits)
    end

    def linked(field)
      title = "SELECT 1 FROM json_each(pages.vals, '$.\"#{field.key}\"') AS linked JOIN pages AS target ON target.id = linked.value " \
        "WHERE #{text("target.title")}"
      "EXISTS (#{title})"
    end

    # By the kind the value is shown as: text and numbers as above.
    def computed(field)
      type = field.value_type
      kind = field.type == "lookup" ? type.target_field&.type : type.try(:shown_as)&.field&.type
      return loose_text(type.sql) if kind.in?(PLAIN) || (field.type == "formula" && type.result_type == :text)
      return number(type.sql) if kind.in?(%w[number currency percent autonumber]) && field.type != "lookup"

      "#{type.sql} IS NOT NULL"
    end

    def one_of(sql, ids)
      ids.empty? ? "0" : sanitize("#{sql} IN (?)", ids)
    end

    def any_of(sql, ids)
      ids.empty? ? "0" : sanitize("EXISTS (SELECT 1 FROM json_each(#{sql}) WHERE value IN (?))", ids)
    end

    def chosen(type) = type.choices.select { holds?(it["name"]) }.map { it["id"] }

    def people = type_members.select { |member| holds?(member.name) || holds?(member.label) }.map(&:id)

    def type_members = @type_members ||= Member.includes(:owner).to_a

    def holds?(text) = Rows::Matches::Texts.fold(text).include?(@term)

    def sanitize(*sql) = ActiveRecord::Base.sanitize_sql_array(sql)
end
