# Reading an uploaded file into rows of text cells, for an import: CSV and
# TSV through Import::Csv, Excel through Import::Xlsx. Each row is [line,
# cells]: its row number in the file (1 is the first), and its cells as text,
# padded to the widest row. Rows with no text at all are left out (a trailing
# blank line, a blank line between rows), keeping the line numbers of the rest.
#
# A file it will not read raises Import::Refused with a sentence: larger than
# MAXIMUM_BYTES, more than READ_ROWS rows or MAXIMUM_COLUMNS columns, a format
# it does not know, or contents it cannot make sense of.
class Import::Source
  MAXIMUM_BYTES = 10.megabytes
  MAXIMUM_COLUMNS = 200
  # Rows read: the rows a table may get, and the rows above them that may be
  # chosen as the header.
  READ_ROWS = Import::MAXIMUM_ROWS + Import::HEADER_CHOICES

  FORMATS = { ".csv" => "csv", ".tsv" => "tsv", ".tab" => "tsv", ".txt" => "csv", ".xlsx" => "xlsx" }.freeze

  # The format for a file name, or nil.
  def self.format_for(filename) = FORMATS[File.extname(filename.to_s).downcase]

  # The rows of the file at path, read as format.
  def self.read(path, format)
    raise Import::Refused, "The file is larger than #{MAXIMUM_BYTES / 1.megabyte} MB. Split it into smaller files." if File.size(path) > MAXIMUM_BYTES

    cells =
      case format
      when "csv", "tsv" then Import::Csv.new(File.binread(path), tab: format == "tsv").rows(READ_ROWS + 1)
      when "xlsx" then Import::Xlsx.new(path).rows(READ_ROWS + 1)
      else raise Import::Refused, "datum imports .csv, .tsv and .xlsx files."
      end
    new(cells).rows
  end

  # cells: rows of cells as read, in file order.
  def initialize(cells)
    @cells = cells
  end

  def rows
    rows = @cells.each_with_index.filter_map do |cells, index|
      texts = cells.map { clean(it) }
      [ index + 1, texts ] if texts.any? { !it.empty? }
    end
    raise Import::Refused, "The file has no rows to import." if rows.empty?
    raise Import::Refused, "The file has more than #{Import::MAXIMUM_ROWS.to_fs(:delimited)} rows. Split it into smaller files." if rows.size > READ_ROWS

    width = rows.map { it.last.size }.max
    raise Import::Refused, "The file has more than #{MAXIMUM_COLUMNS} columns. A table can take #{MAXIMUM_COLUMNS} fields from one file." if width > MAXIMUM_COLUMNS

    trailing = rows.map { |_, cells| cells.rindex { !it.empty? } }.max + 1
    rows.map { |line, cells| [ line, (cells + [ "" ] * width).first(trailing) ] }
  end

  private
    # A cell as text: never anything but a string, without NUL characters.
    def clean(value) = value.to_s.delete("\u0000")
end
