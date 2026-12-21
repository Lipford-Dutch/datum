# What a cell shows, as Find reads it (#101), and whether it holds a term.
# Numbers show the grid's text ("$5,100.00") and plain digits ("5100");
# dates the grid's medium date ("Feb 8, 2027", with the time on the
# workspace's clock: "Dec 20, 2026, 11:30 PM") and the ISO text ("2026-12-20
# 23:30"); choices, people and files their names; a link its rows' titles,
# read for the member (Computed::Reading); a lookup, rollup or formula the
# value it shows. Texts are folded (Texts.fold) before they are compared.
#
# A table has up to 10,000 rows, so a field is skipped when no text of its
# kind could hold the term (a number for "garden"), and a field's answer
# for a value is worked out once.
class Rows::Matches::Texts
  DAY = "%b %-d, %Y".freeze
  TIME = "%b %-d, %Y, %-l:%M %p".freeze
  # The letters a date or time can show: month names and AM or PM.
  DATE_LETTERS = "janfebmaraprmayjunjulaugsepoctnovdecampm".chars.to_set.freeze
  NUMBER = /\A[\d.,\-%\s]*\z/
  NUMBERS = %w[number currency percent autonumber rollup].freeze
  DATES = %w[date created_time updated_time].freeze
  PLAIN = %w[text long_text url email phone].freeze

  # A checkbox shows a tick, not a word.
  def self.searched?(field) = field.type != "checkbox"

  # Lower case, accents dropped and any run of spaces as one space.
  def self.fold(text)
    text = text.to_s
    return text.downcase if text.ascii_only?

    text.unicode_normalize(:nfkd).gsub(MARKS, "").downcase.gsub(/[[:space:]]+/, " ")
  end
  MARKS = /\p{Mn}+/

  def initialize(table, fields, term, access)
    @table = table
    @fields = fields
    @term = term
    @access = access
    @memo = Hash.new { |hash, key| hash[key] = {} }
    @possible = fields.to_h { [ it.key, possible?(it) ] }
    @digits = term.delete("^0-9")
  end

  # The fields worth looking in, for the term.
  def fields = @fields.select { @possible[it.key] }

  # Reads what a block of rows needs at once: linked titles and file names.
  def block(rows)
    @reading = Computed::Reading.new(@table, @fields, rows, @access, shown: Computed::Reading::ALL) if @fields.any?(&:link?)
    @files = files(rows) if @fields.any? { it.type == "attachment" }
    self
  end

  # Whether field's cell in row shows the term.
  def match?(field, row)
    return titles(field, row).any? { holds?(it) } if field.link?

    value = field.value_type.read(row)
    return false if value.nil? || value == [] || value == ""
    return holds?(value) if PLAIN.include?(field.type) && value.is_a?(String)

    memo = @memo[field.key]
    memo.fetch(value) { memo[value] = digits?(field, value) && of(field.value_type, value).any? { holds?(it) } }
  end

  # The texts a value of type shows, not yet folded.
  def of(type, value)
    return [] if value.nil? || value == [] || value == ""

    case type
    when Field::Types::Checkbox then []
    when Field::Types::Attachment then Array(value).filter_map { @files&.[](it) }
    when Field::Types::Lookup then computed(type, value) { Array(value).flat_map { item(type.target_field&.value_type, it) } }
    when Field::Types::Computed then computed(type, value) { shown(type, value) }
    when Field::Types::Date then type.options["include_time"] == true ? time(value) : day(value)
    when Field::Types::CreatedTime then time(value)
    when Field::Types::Number, Field::Types::Person then [ type.format(value), type.text(value) ]
    else [ type.format(value) ]
    end
  end

  private
    # Text that holds the term as it is needs no folding.
    def holds?(text) = text.downcase.include?(@term) || (!text.ascii_only? && self.class.fold(text).include?(@term))

    # A number's digits, without the grouping, symbol and sign it is shown
    # with, hold the term's, or it cannot match: checked before formatting.
    def digits?(field, value)
      return true unless NUMBERS.include?(field.type) && @digits.present?

      field.value_type.text(value).delete("^0-9").include?(@digits)
    end

    # Whether any value of field could show the term: a number or a date
    # shows only so many characters. Formulas, lookups and rollups of
    # other kinds are always looked in.
    def possible?(field)
      kind = field.computed? ? field.value_type.try(:shown_as)&.field&.type : field.type
      kind = nil if field.type == "lookup"
      if NUMBERS.include?(kind)
        symbol = self.class.fold(field.value_type.try(:shown_as)&.field&.options&.dig("symbol") || field.options["symbol"])
        @term.delete(symbol.to_s).match?(NUMBER)
      elsif DATES.include?(kind)
        @term.match?(/\A[\d\s,:\-a-z]*\z/) && @term.delete("^a-z").chars.all? { DATE_LETTERS.include?(it) }
      else
        true
      end
    end

    def titles(field, row)
      value = @reading.json(field, row)
      value.is_a?(Hash) && value["rows"] ? value["rows"].map { it["title"].presence || "Untitled" } : []
    end

    def item(type, value) = type ? of(type, value) : [ value.to_s ]

    def computed(type, value)
      type.error?(value) ? [ "Error" ] : yield
    end

    # A formula's or rollup's value, as the kind it is shown as.
    def shown(type, value)
      return [ type.format(value) ] if value == true || value == false

      kind = type.shown_as
      Array(value).flat_map { kind ? of(kind, it) : [ it.to_s ] }
    end

    def day(value)
      [ ::Date.iso8601(value.to_s).strftime(DAY), value.to_s ]
    rescue ::Date::Error
      [ value.to_s ]
    end

    def time(value)
      local = Clock.local(value)
      [ local.strftime(TIME), local.strftime("%Y-%m-%d %H:%M") ]
    rescue ArgumentError
      [ value.to_s ]
    end

    # { signed id => file name } for the rows' files, read in one go.
    def files(rows)
      ActiveRecord::Associations::Preloader.new(records: rows, associations: { files_attachments: :blob }).call
      rows.flat_map(&:files_attachments).to_h { [ it.blob.signed_id, it.blob.filename.to_s ] }
    end
end
