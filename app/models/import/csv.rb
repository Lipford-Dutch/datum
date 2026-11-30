require "csv"

# A CSV or TSV file's rows, as text. The encoding is found from the bytes:
# UTF-8 with or without a byte order mark, UTF-16 (little or big endian,
# with a mark, or without one when every other byte is zero), and otherwise
# Windows-1252, which every byte decodes in. The delimiter is the one of
# comma, semicolon, tab and bar that splits the first rows most evenly into
# more than one cell (a .tsv file prefers tab). Quoted cells may hold line
# breaks and delimiters; a stray quote inside a cell is kept as written.
class Import::Csv
  DELIMITERS = [ ",", ";", "\t", "|" ].freeze
  SAMPLE_BYTES = 64.kilobytes
  SAMPLE_ROWS = 50

  def initialize(bytes, tab: false)
    @bytes = bytes.b
    @tab = tab
  end

  # At most limit rows, each a list of cells (nil for an empty one).
  def rows(limit)
    text = decoded
    separator = delimiter(text)
    CSV.new(text, col_sep: separator, liberal_parsing: true).each.first(limit)
  rescue CSV::MalformedCSVError => error
    line = error.message[/line (\d+)/, 1]
    raise Import::Refused, "The file could not be read as #{@tab ? "TSV" : "CSV"}#{" at line #{line}" if line}: a quoted cell is not closed."
  end

  # The text as UTF-8.
  def decoded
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

    # The first rows of the sample; a row cut off at its end is left out.
    def sample_rows(sample, separator)
      rows = []
      CSV.new(sample, col_sep: separator, liberal_parsing: true).each do |row|
        rows << row
        break if rows.size >= SAMPLE_ROWS
      end
      rows
    rescue CSV::MalformedCSVError
      rows
    end
end
