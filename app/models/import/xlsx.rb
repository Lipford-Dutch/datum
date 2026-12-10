require "zip"

# An Excel workbook's first sheet, as rows of text, read one row at a time
# (M13): rubyzip opens the parts, Nokogiri's pull reader (libxml2, already in
# the bundle for Action Text) reads each part as a stream, never as a whole
# document. Only cell values are read, as the workbook last saved them: a
# formula's cell gives the value Excel stored for it, no macro runs, no
# external link or entity is followed.
#
# Every limit holds as it reads, before anything is allocated for it:
#   - before a byte is inflated, the sizes the zip's entries declare are
#     added up (MAXIMUM_EXPANDED) and counted (MAXIMUM_ENTRIES); rubyzip
#     stops an entry that inflates past the size it declared;
#   - the shared strings stop at MAXIMUM_SHARED_STRINGS or
#     MAXIMUM_SHARED_CHARACTERS;
#   - a row stops at its first cell past the column limit, read from the
#     cell's reference: rows are never padded out to a far column;
#   - a cell's text is capped at MAXIMUM_CELL characters; libxml2's own
#     10 MB text-node limit stops an enormous single text node before it
#     can fill memory, and datum refuses it with a sentence naming the cell.
# A workbook without styles reads its dates as the numbers Excel keeps
# them as (styled? is false, and the preview says so).
class Import::Xlsx
  MAXIMUM_EXPANDED = 100.megabytes
  MAXIMUM_ENTRIES = 1_000
  MAXIMUM_SHARED_STRINGS = 500_000
  MAXIMUM_SHARED_CHARACTERS = 20_000_000
  MAXIMUM_CELL = 200_000
  # Excel's built-in number formats that are dates or times.
  DATE_FORMATS = [ *14..22, *45..47 ].freeze
  READER = Nokogiri::XML::Reader
  OPTIONS = Nokogiri::XML::ParseOptions.new.nonet.nocdata

  class TooWide < StandardError; end

  # The pull reader asks for a few kilobytes at a time, and each read of a
  # zip entry inflates afresh; reading the entry 64 KB at a time and handing
  # the reader slices of it makes a large part about five times quicker.
  class Buffered
    CHUNK = 64.kilobytes

    def initialize(io)
      @io = io
      @buffer = "".b
    end

    def read(length, out = nil)
      while @buffer.bytesize < length && (chunk = @io.read(CHUNK))
        @buffer << chunk
      end
      return nil if @buffer.empty?

      part = @buffer.byteslice(0, length)
      @buffer = @buffer.byteslice(length..) || "".b
      out ? out.replace(part) : part
    end
  end

  # The checks an upload makes before the file is kept: a zip, of a size
  # and a number of parts datum will read.
  def self.check(path)
    raise Import::Refused, "The file is not an Excel workbook (.xlsx)." unless File.binread(path, 4) == "PK\x03\x04".b

    Zip::File.open(path) do |zip|
      entries = zip.entries
      raise Import::Refused, "The workbook holds too many parts to read." if entries.size > MAXIMUM_ENTRIES
      if entries.sum { it.size.to_i } > MAXIMUM_EXPANDED
        raise Import::Refused, "The workbook expands to more than #{MAXIMUM_EXPANDED / 1.megabyte} MB. Save it as CSV, or split it, and try again."
      end
      raise Import::Refused, "The file could not be read as an Excel workbook (.xlsx)." unless zip.find_entry("xl/workbook.xml")
    end
  rescue Zip::Error
    raise Import::Refused, "The file could not be read as an Excel workbook (.xlsx)."
  end

  attr_reader :styled

  def initialize(path)
    @path = path
    @styled = true
  end

  # Yields [row number, cells] for each row of the first sheet, at most
  # columns cells each.
  def each_row(columns:, &)
    self.class.check(@path)
    Zip::File.open(@path) do |zip|
      @zip = zip
      sheet, date1904 = first_sheet
      @epoch = date1904 ? Date.new(1904, 1, 1) : Date.new(1899, 12, 30)
      @shared = shared_strings
      @dates = date_styles
      read(sheet) { |reader| rows(reader, columns, &) }
    end
  rescue TooWide
    raise Import::Refused, "The file has more than #{columns} columns. A table can take #{columns} fields from one file."
  rescue Nokogiri::XML::SyntaxError => error
    if error.message.match?(/Text node too long|Huge input lookup/i)
      raise Import::Refused, "A cell in the workbook holds more text than datum reads from one cell. Shorten it, or save the file as CSV, and try again."
    end
    raise Import::Refused, "The file could not be read as an Excel workbook (.xlsx)."
  rescue Zip::Error, ArgumentError, RangeError
    raise Import::Refused, "The file could not be read as an Excel workbook (.xlsx)."
  end

  private
    # Streams the part at name through the pull reader; nil when it is missing.
    def read(name)
      entry = @zip.find_entry(name) or return nil
      entry.get_input_stream { |io| yield READER.from_io(Buffered.new(io), nil, nil, OPTIONS.to_i) }
    end

    # The first sheet's part, and whether the workbook counts dates from 1904.
    def first_sheet
      id = nil
      date1904 = false
      read("xl/workbook.xml") do |reader|
        reader.each do |node|
          next unless node.node_type == READER::TYPE_ELEMENT

          date1904 = %w[1 true].include?(node.attribute("date1904")) if node.local_name == "workbookPr"
          if node.local_name == "sheet"
            id = node.attributes["id"] # r:id, the relationship to the sheet's part
            break
          end
        end
      end
      raise Import::Refused, "The workbook has no sheets." unless id

      target = nil
      read("xl/_rels/workbook.xml.rels") do |reader|
        reader.each do |node|
          next unless node.node_type == READER::TYPE_ELEMENT && node.local_name == "Relationship" && node.attribute("Id") == id

          target = node.attribute("Target")
          break
        end
      end
      raise Import::Refused, "The workbook's first sheet could not be found." if target.blank?

      [ target.start_with?("/") ? target.delete_prefix("/") : File.join("xl", target), date1904 ]
    end

    # Each shared string's text (its runs joined, phonetic runs left out).
    # The part declares how many it holds (uniqueCount): past the limit, it
    # is refused before one is read; a part that understates it is stopped
    # at the limit as it is read. The loop does as little per node as it
    # can: the node type first, a name only for elements, no copies.
    def shared_strings
      strings = []
      characters = 0
      element, finish, text_node, whitespace, cdata = READER::TYPE_ELEMENT, READER::TYPE_END_ELEMENT, READER::TYPE_TEXT,
        READER::TYPE_SIGNIFICANT_WHITESPACE, READER::TYPE_CDATA
      read("xl/sharedStrings.xml") do |reader|
        text = nil
        phonetic = false
        capture = false
        reader.each do |node|
          type = node.node_type
          if type == text_node || type == whitespace || type == cdata
            next unless capture

            value = node.value
            characters += value.length
            too_much_text! if characters > MAXIMUM_SHARED_CHARACTERS
            room = MAXIMUM_CELL - text.length
            text << (value.length <= room ? value : value[0, room]) if room > 0
          elsif type == element
            case node.local_name
            when "si" then text = +""
            when "t" then capture = !phonetic && text && !node.empty_element?
            when "rPh" then phonetic = true
            when "sst" then too_many_strings! if node.attribute("uniqueCount").to_i > MAXIMUM_SHARED_STRINGS
            end
          elsif type == finish
            case node.local_name
            when "si"
              strings << text
              too_many_strings! if strings.size > MAXIMUM_SHARED_STRINGS
              text = nil
              capture = false
            when "t" then capture = false
            when "rPh" then phonetic = false
            end
          end
        end
      end
      strings
    end

    def too_many_strings!
      raise Import::Refused, "The workbook holds more than #{MAXIMUM_SHARED_STRINGS.to_fs(:delimited)} different texts. Save it as CSV, or split it, and try again."
    end

    def too_much_text!
      raise Import::Refused, "The workbook holds more text than datum reads from one file. Save it as CSV, or split it, and try again."
    end

    # For each cell style, whether it shows a date. Empty without styles.
    def date_styles
      custom = {}
      styles = []
      found = read("xl/styles.xml") do |reader|
        in_cell_styles = false
        reader.each do |node|
          if node.node_type == READER::TYPE_ELEMENT
            case node.local_name
            when "numFmt" then custom[node.attribute("numFmtId").to_i] = node.attribute("formatCode").to_s
            when "cellXfs" then in_cell_styles = true
            when "xf" then styles << date_format?(node.attribute("numFmtId").to_i, custom) if in_cell_styles
            end
          elsif node.node_type == READER::TYPE_END_ELEMENT && node.local_name == "cellXfs"
            in_cell_styles = false
          end
        end
        true
      end
      @styled = found.present?
      styles
    end

    def date_format?(id, custom)
      return true if DATE_FORMATS.include?(id)
      return false unless (code = custom[id])

      plain = code.gsub(/"[^"]*"|\\.|\[[^\]]*\]/, "")
      plain.match?(/[dmyhs]/i) && !plain.match?(/\A(general|@)\z/i)
    end

    def rows(reader, columns)
      line = 0
      cells = nil
      cell = nil
      reader.each do |node|
        case node.node_type
        when READER::TYPE_ELEMENT
          case node.local_name
          when "row"
            line = node.attribute("r")&.to_i || line + 1
            cells = []
            yield [ line, cells ] if node.empty_element?
          when "c"
            next unless cells

            index = node.attribute("r") ? column_index(node.attribute("r")) : cells.size
            raise TooWide if index >= columns

            cell = { index: index, type: node.attribute("t"), style: node.attribute("s").to_i, text: +"", capture: false }
            store(cells, cell) if node.empty_element?
            cell = nil if node.empty_element?
          when "v", "t"
            cell[:capture] = true if cell && !node.empty_element?
          end
        when READER::TYPE_TEXT, READER::TYPE_SIGNIFICANT_WHITESPACE, READER::TYPE_CDATA
          if cell && cell[:capture] && (room = MAXIMUM_CELL - cell[:text].length) > 0
            value = node.value
            cell[:text] << (value.length <= room ? value : value[0, room])
          end
        when READER::TYPE_END_ELEMENT
          case node.local_name
          when "v", "t" then cell[:capture] = false if cell
          when "c"
            store(cells, cell) if cell && cells
            cell = nil
          when "row"
            yield [ line, cells.map { it.to_s } ] if cells
            cells = nil
          end
        end
      end
    end

    def store(cells, cell)
      cells[cell[:index]] = text(cell)
    end

    # A cell reference's column, from 0 (A1 is 0, XFD9 is 16383).
    def column_index(reference)
      letters = reference[/\A[A-Z]{1,3}/i] or raise ArgumentError, "bad cell reference"
      letters.upcase.each_char.reduce(0) { |sum, char| sum * 26 + char.ord - 64 } - 1
    end

    # A cell as text: dates as YYYY-MM-DD (with the time when it has one),
    # numbers in plain digits to 15 significant digits, ticks as TRUE or FALSE.
    def text(cell)
      value = cell[:text]
      case cell[:type]
      when "s" then @shared[value.to_i] || ""
      when "inlineStr", "str" then value
      when "b" then value.strip == "1" ? "TRUE" : "FALSE"
      when "e" then ""
      when "d" then value.strip
      else
        return "" if value.strip.empty?

        number = Float(value.strip)
        @dates[cell[:style]] ? date(number) : plain(number)
      end
    end

    def date(serial)
      days = serial.floor
      seconds = ((serial - days) * 86_400).round
      days, seconds = days + 1, 0 if seconds == 86_400 # within half a second of midnight
      day = @epoch + days
      return day.iso8601 if seconds.zero?

      format("%s %02d:%02d:%02d", day.iso8601, seconds / 3600, seconds / 60 % 60, seconds % 60)
    end

    def plain(number)
      return number.to_s unless number.finite?

      BigDecimal(format("%.15g", number)).then { it.frac.zero? ? it.to_i.to_s : it.to_s("F") }
    end
end
