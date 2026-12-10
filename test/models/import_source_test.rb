require "test_helper"

# Reading files to import: CSV in the encodings and shapes spreadsheets save
# them in, and .xlsx with its zip guarded.
class ImportSourceTest < ActiveSupport::TestCase
  ROWS = [ [ 1, [ "Name", "Note" ] ], [ 2, [ "Café", "Größe" ] ] ].freeze

  test "UTF-8 with and without a byte order mark" do
    assert_equal ROWS, read("\xEF\xBB\xBFName,Note\nCafé,Größe\n".b)
    assert_equal ROWS, read("Name,Note\r\nCafé,Größe\r\n")
  end

  test "UTF-16 little and big endian, with a mark and without one" do
    text = "Name,Note\r\nCafé,Größe\r\n"
    assert_equal ROWS, read("\xFF\xFE".b + text.encode("UTF-16LE").b)
    assert_equal ROWS, read("\xFE\xFF".b + text.encode("UTF-16BE").b)
    assert_equal ROWS, read(text.encode("UTF-16LE").b)
    assert_equal ROWS, read(text.encode("UTF-16BE").b)
  end

  test "Windows-1252, which Excel saves CSV in" do
    assert_equal [ [ 1, [ "Name", "Price" ] ], [ 2, [ "Café “deck”", "€5" ] ] ], read("Name,Price\nCafé “deck”,€5\n".encode("Windows-1252").b)
  end

  test "quoted cells keep line breaks, delimiters and quotes" do
    rows = read(%(Name,Note\n"Roof","Line one\nline two, with a comma"\n"Say ""hi""",x\n))
    assert_equal [ 2, [ "Roof", "Line one\nline two, with a comma" ] ], rows[1]
    assert_equal [ 3, [ "Say \"hi\"", "x" ] ], rows[2]
  end

  test "semicolon, tab and bar delimiters are found; a .tsv prefers tab" do
    assert_equal [ "Name", "Price" ], read("Name;Price\nRoof;1,5\nGate;2\n").first.last
    assert_equal [ "Name", "Price, each" ], read("Name\tPrice, each\nRoof\t1\n").first.last
    assert_equal [ "Name", "Price" ], read("Name|Price\nRoof|1\n").first.last
    assert_equal [ "Name only" ], read("Name only\nRoof\n", "jobs.tsv").first.last
  end

  test "ragged rows come as they are, blank lines left out, and line numbers kept" do
    rows = read("Name,Price,Note\nRoof,1\n\nGate,2,late,extra\n,,\n\n")
    assert_equal [ [ 1, [ "Name", "Price", "Note" ] ], [ 2, [ "Roof", "1" ] ], [ 4, [ "Gate", "2", "late", "extra" ] ] ], rows, "the preview pads them"
  end

  test "a file too large, too long, too wide, empty or of another kind is refused with a sentence" do
    assert_refused("larger than 10 MB") { read("a" * (Import::Source::MAXIMUM_BYTES + 1)) }
    assert_refused("more than 10,000 rows") { read("Name\n" + "x\n" * (Import::Source::READ_ROWS + 1)) }
    assert_refused("more than 200 columns") { read((1..201).map { "c#{it}" }.join(",") + "\n") }
    assert_refused("no rows") { read("\n\n,,\n") }
    assert_refused("datum imports .csv, .tsv and .xlsx") { Import::Source.read(path_for("x", "jobs.pdf"), nil) }
    assert_refused("a quoted cell is not closed") { read(%(Name\n"Roof\n)) }
  end

  test "an .xlsx gives its first sheet's values: no formula is worked out" do
    rows = Import::Source.read(path_for(xlsx([ [ "Name", "Price", "Total", "Paid", "Due" ], [ "Roof", 1200.5, [ :formula, "B2*2", 2401 ], true, Date.new(2026, 3, 4) ],
      [ "=HYPERLINK(\"http://evil\")", 0.1 + 0.2, nil, false, nil ] ]), "jobs.xlsx"), "xlsx")
    assert_equal [ 1, [ "Name", "Price", "Total", "Paid", "Due" ] ], rows[0]
    assert_equal [ 2, [ "Roof", "1200.5", "2401", "TRUE", "2026-03-04" ] ], rows[1]
    assert_equal [ 3, [ "=HYPERLINK(\"http://evil\")", "0.3", "", "FALSE" ] ], rows[2], "a formula's text is a string, and floats lose their binary noise"
  end

  test "an .xlsx that expands past the limit is refused before it is read" do
    # The sheet itself holds 101 MB of spaces: reading it would inflate them all.
    sheet = ->(zip) do
      zip.write(%(<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>))
      101.times { zip.write(" " * 1.megabyte) }
      zip.write("</sheetData></worksheet>")
    end
    content = xlsx([ [ "Name" ] ], extra: { "xl/worksheets/sheet1.xml" => sheet })
    assert_operator content.bytesize, :<, Import::Source::MAXIMUM_BYTES, "small on disk"
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    assert_refused("expands to more than 100 MB") { Import::Source.read(path_for(content, "bomb.xlsx"), "xlsx") }
    assert_operator Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started, :<, 1.0, "refused from the sizes the zip declares, without inflating it"
  end

  test "a file that is not a workbook is refused as one" do
    assert_refused("is not an Excel workbook") { Import::Source.read(path_for("Name,Price\n", "jobs.xlsx"), "xlsx") }
    assert_refused("could not be read as an Excel workbook") { Import::Source.read(path_for(xlsx([ [ "Name" ] ], extra: { "xl/workbook.xml" => "<workbook" }), "jobs.xlsx"), "xlsx") }
  end

  test "a time that rounds up to midnight is the next day's" do
    rows = read(xlsx([ [ "When" ], [ Date.new(2026, 3, 4) ] ], extra: { "xl/worksheets/sheet1.xml" => sheet_xml([ [ "When" ] ]).sub("</sheetData>",
      %(<row r="2"><c r="A2" s="1"><v>46085.999999</v></c></row><row r="3"><c r="A3" s="1"><v>46085.5</v></c></row></sheetData>)) }), "jobs.xlsx")
    assert_equal [ "2026-03-05", "2026-03-04 12:00:00" ], rows.drop(1).map { it.last.first }
  end

  test "a small workbook that names one long text in many cells is refused at the limit on all its text" do
    long = "x" * 100_000
    cells = ("A".."J").map { |column| ->(row) { %(<c r="#{column}#{row}" t="s"><v>0</v></c>) } }
    rows = (1..1_000).map { |row| %(<row r="#{row}">#{cells.map { it.(row) }.join}</row>) }.join
    content = xlsx([], extra: { "xl/sharedStrings.xml" => "<sst><si><t>#{long}</t></si></sst>",
      "xl/worksheets/sheet1.xml" => "<worksheet><sheetData>#{rows}</sheetData></worksheet>" })
    assert_operator content.bytesize, :<, 30_000
    seen = 0
    error = assert_raises(Import::Refused) { Import::Source.new(uploaded(content, "long.xlsx").path, "xlsx").each_row { seen += 1 } }
    assert_equal "The file holds more text than datum reads from one file. Split it into smaller files.", error.message
    assert_equal Import::Source::MAXIMUM_TEXT / (10 * long.length), seen
  end

  private
    def read(content, name = "jobs.csv") = Import::Source.read(path_for(content, name), Import::Source.format_for(name))

    # The file is kept for the test's lifetime: dropped, its Tempfile is
    # deleted by the garbage collector, which a busy run can reach before
    # the file is read (M15: ENOENT under load).
    def path_for(content, name) = ((@files ||= []) << uploaded(content, name)).last.path

    def assert_refused(words, &)
      error = assert_raises(Import::Refused, &)
      assert_includes error.message, words
    end
end
