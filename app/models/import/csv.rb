require "strscan"

# A CSV or TSV file's rows, as text, read one row at a time (M13).
#
# The encoding is found from the bytes: UTF-8 with or without a byte order
# mark, UTF-16 (little or big endian, with a mark, or without one when every
# other byte is zero), and otherwise Windows-1252, which every byte decodes
# in. The delimiter is the one of comma, semicolon, tab and bar that splits
# the first rows most evenly into more than one cell (a .tsv prefers tab).
#
# Rows are split here rather than by Ruby's CSV, so the limits hold as it
# reads: a row is refused at its first cell past MAXIMUM_COLUMNS, before
# the rest of it is made into cells, so a line of ten million commas costs
# nothing. Quoted cells may hold line breaks, delimiters and doubled quotes;
# a stray quote inside an unquoted cell is kept as written; lines may end in
# CRLF, LF or CR, mixed in one file.
class Import::Csv
  DELIMITERS = [ ",", ";", "\t", "|" ].freeze
  SAMPLE_BYTES = 64.kilobytes
  SAMPLE_ROWS = 50
  SNIFF_BYTES = 8.kilobytes
  # Bytes that never appear in text: controls other than tab, line feed,
  # form feed and carriage return.
  CONTROL = /[\x00-\x08\x0B\x0E-\x1F\x7F]/n

  class TooWide < StandardError; end

  # Whether bytes (the start of a file) look like text: a byte order mark,
  # UTF-16 without one, or nearly no control characters.
  def self.text?(bytes)
    sample = bytes.b.byteslice(0, SNIFF_BYTES)
    return true if sample.start_with?("\xEF\xBB\xBF".b, "\xFF\xFE".b, "\xFE\xFF".b)
    return true if new(sample).send(:utf16_without_mark)

    sample.scan(CONTROL).size <= sample.bytesize / 100
  end

  def initialize(bytes, tab: false)
    @bytes = bytes.b
    @tab = tab
  end

  # Yields each row as a list of cells (text), at most columns of them.
  def each_row(columns:, &)
    text = decoded
    split(text, delimiter(text), columns: columns, &)
  rescue TooWide
    raise Import::Refused, "The file has more than #{columns} columns. A table can take #{columns} fields from one file."
  end

  # The text as UTF-8.
  def decoded
    @decoded ||= begin
      text =
        if @bytes.start_with?("\xEF\xBB\xBF".b) then utf8(@bytes.byteslice(3..))
        elsif @bytes.start_with?("\xFF\xFE".b) then utf16(@bytes.byteslice(2..), "UTF-16LE")
        elsif @bytes.start_with?("\xFE\xFF".b) then utf16(@bytes.byteslice(2..), "UTF-16BE")
        elsif (endian = utf16_without_mark) then utf16(@bytes, endian)
        elsif (text = utf8(@bytes)).valid_encoding? then text
        else @bytes.dup.force_encoding("Windows-1252").encode("UTF-8", invalid: :replace, undef: :replace)
        end
      raise Import::Refused, "The file's text could not be read. Save it as CSV in UTF-8 and try again." unless text.valid_encoding?

      text
    end
  end

  private
    def utf8(bytes) = bytes.dup.force_encoding("UTF-8")

    def utf16(bytes, encoding)
      bytes.dup.force_encoding(encoding).encode("UTF-8", invalid: :replace, undef: :replace)
    end

    # Text in UTF-16 with no mark: most characters are ASCII, so one byte of
    # each pair is zero. nil when it does not look like that.
    def utf16_without_mark
      sample = @bytes.byteslice(0, 2_000)
      return if sample.bytesize < 4

      even = (0...sample.bytesize).step(2).count { sample.getbyte(it).zero? }
      odd = (1...sample.bytesize).step(2).count { sample.getbyte(it).zero? }
      pairs = sample.bytesize / 2
      if odd > pairs * 0.4 && even < pairs * 0.05 then "UTF-16LE"
      elsif even > pairs * 0.4 && odd < pairs * 0.05 then "UTF-16BE"
      end
    end

    # The delimiter that splits the first rows into the same number of cells,
    # more than one, most often; then the one giving more cells.
    def delimiter(text)
      sample = text[0, SAMPLE_BYTES]
      preferred = @tab ? "\t" : ","
      scored = DELIMITERS.map do |separator|
        counts = sample_rows(sample, separator).map(&:size)
        mode, times = counts.tally.max_by { |count, seen| [ seen, count ] }
        score = mode.to_i > 1 ? [ times.to_f / counts.size, mode ] : [ 0, 0 ]
        [ separator, score ]
      end
      best = scored.max_by { |separator, score| [ *score, separator == preferred ? 1 : 0 ] }
      best.last.first.zero? ? preferred : best.first
    end

    # The first rows of the sample; a row cut off at the sample's end, or
    # past the column limit, ends it.
    def sample_rows(sample, separator)
      rows = []
      split(sample, separator, columns: Import::Source::MAXIMUM_COLUMNS) do |row|
        rows << row
        break if rows.size >= SAMPLE_ROWS
      end
      rows
    rescue Import::Refused, TooWide
      rows
    end

    # The rows of text split by separator: a small state machine over a
    # StringScanner, one cell at a time.
    def split(text, separator, columns:)
      scanner = StringScanner.new(text)
      plain = /[^#{Regexp.escape(separator)}\r\n]*/
      line_end = /\r\n|\n|\r/
      line = 1
      until scanner.eos?
        row = []
        started = line
        loop do
          cell =
            if scanner.skip(/"/)
              quoted(scanner, started) { |breaks| line += breaks }.tap { |text_| text_ << scanner.scan(plain) }
            else
              scanner.scan(plain)
            end
          row << cell
          raise TooWide if row.size > columns

          next if scanner.skip(separator)

          line += 1 if scanner.skip(line_end)
          break
        end
        yield row
      end
    end

    # A quoted cell's text, the opening quote already read; doubled quotes are one.
    def quoted(scanner, started)
      cell = +""
      loop do
        part = scanner.scan(/[^"]*/)
        yield part.count("\n") + part.scan(/\r(?!\n)/).size
        cell << part
        if scanner.skip(/""/)
          cell << '"'
        elsif scanner.skip(/"/)
          return cell
        else
          raise Import::Refused, "The file could not be read as #{@tab ? "TSV" : "CSV"} at line #{started}: a quoted cell is not closed."
        end
      end
    end
end
