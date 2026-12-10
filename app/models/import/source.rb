# Reading an uploaded file for an import (M13), one row at a time, with every
# limit enforced as it reads: CSV and TSV through Import::Csv, Excel through
# Import::Xlsx. check makes the cheap checks an upload may make in the
# request; each_row reads, and runs only in the background.
#
# Each row is [line, cells]: its row number in the file (1 is the first), and
# its cells as text. A row with no text at all is left out (a trailing blank
# line, a blank line between rows), keeping the line numbers of the rest;
# except the first, which may be a header of empty names. A file datum will
# not read raises Import::Refused with a sentence: larger than MAXIMUM_BYTES,
# more than READ_ROWS rows, MAXIMUM_COLUMNS columns or MAXIMUM_TEXT
# characters, not text, a format it
# does not know, or contents it cannot make sense of.
class Import::Source
  MAXIMUM_BYTES = 10.megabytes
  MAXIMUM_COLUMNS = 200
  # The characters in all its cells together, as they are read: a workbook of
  # a few kilobytes can name one long text in every cell.
  MAXIMUM_TEXT = 25_000_000
  # Rows read: the rows a table may get, and the rows above them that may be
  # chosen as the header.
  READ_ROWS = Import::MAXIMUM_ROWS + Import::HEADER_CHOICES

  FORMATS = { ".csv" => "csv", ".tsv" => "tsv", ".tab" => "tsv", ".txt" => "csv", ".xlsx" => "xlsx" }.freeze

  # The format for a file name, or nil.
  def self.format_for(filename) = FORMATS[File.extname(filename.to_s).downcase]

  # The checks an upload makes before the file is kept: its size, and that
  # it is text (CSV) or a zip of parts that fit (Excel). Reads at most a few
  # kilobytes and the zip's list of parts.
  def self.check(path, format)
    raise Import::Refused, "The file is larger than #{MAXIMUM_BYTES / 1.megabyte} MB. Split it into smaller files." if File.size(path) > MAXIMUM_BYTES

    case format
    when "csv", "tsv"
      raise Import::Refused, "The file is not text, so it cannot be read as #{format.upcase}." unless Import::Csv.text?(File.binread(path, Import::Csv::SNIFF_BYTES).to_s)
    when "xlsx" then Import::Xlsx.check(path)
    else raise Import::Refused, "datum imports .csv, .tsv and .xlsx files."
    end
  end

  # All the rows at once, for a small file (tests and the console).
  def self.read(path, format) = new(path, format).to_enum(:each_row).to_a

  attr_reader :path, :format

  def initialize(path, format)
    @path = path
    @format = format
  end

  # Whether dates read as dates (false for a workbook without styles).
  def styled? = @reader.respond_to?(:styled) ? @reader.styled : true

  def each_row
    self.class.check(path, format)
    kept = 0
    @reader = format == "xlsx" ? Import::Xlsx.new(path) : Import::Csv.new(File.binread(path), tab: format == "tsv")
    rows = format == "xlsx" ? @reader.to_enum(:each_row, columns: MAXIMUM_COLUMNS) : csv_rows
    first = true
    characters = 0
    rows.each do |line, cells|
      characters += cells.sum { it.to_s.length }
      raise Import::Refused, "The file holds more text than datum reads from one file. Split it into smaller files." if characters > MAXIMUM_TEXT

      texts = cells.map { it.to_s.delete("\u0000") }
      blank = texts.none? { !it.empty? }
      keep = !blank || (first && line == 1 && texts.size > 1)
      first = false
      next unless keep

      kept += 1
      raise Import::Refused, "The file has more than #{Import::MAXIMUM_ROWS.to_fs(:delimited)} rows. Split it into smaller files." if kept > READ_ROWS

      yield [ line, texts ]
    end
    raise Import::Refused, "The file has no rows to import." if kept.zero?
  end

  private
    def csv_rows
      Enumerator.new do |rows|
        line = 0
        @reader.each_row(columns: MAXIMUM_COLUMNS) { rows << [ line += 1, it ] }
      end
    end
end
