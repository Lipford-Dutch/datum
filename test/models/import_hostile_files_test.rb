require "test_helper"

# Round 1 of the edge-case pass on M13's import: hostile and careless files.
# Every limit holds while the file is read, in the background; the upload
# request only keeps the file.
class ImportHostileFilesTest < ActiveSupport::TestCase
  # What each refusal may cost. Work is counted, not memory measured: the
  # process's resident memory holds whatever ran before in it and grows as
  # each system's allocator likes (151 to 202 MB on macOS for what Linux does
  # in 10), so a bound on it fails by chance. Counted instead: the bytes
  # inflated from the workbook, and the objects Ruby made, neither of which
  # depends on the machine. Reading a whole file where it should stop at the
  # first bad cell costs a hundred times each bound.
  QUICK = 3.0 # seconds of processor, for a refusal that stops at once
  QUICK_OBJECTS = 100_000 # about 20,000 each, most of them the database's
  QUICK_BYTES = 1.megabyte # Import::Xlsx::Buffered reads 64 KB at a time
  STREAMED = 20.0 # seconds of processor, for 500,000 shared strings read before the refusal

  test "a small workbook whose cells sit at the last column is refused at the first such cell, in little work and time" do
    rows = Array.new(10_000) { |i| %(<row r="#{i + 1}"><c r="XFD#{i + 1}" t="inlineStr"><is><t>x</t></is></c></row>) }.join
    file = uploaded(xlsx([ [ "Name" ] ], extra: { "xl/worksheets/sheet1.xml" => sheet(rows) }), "wide.xlsx")
    assert_operator File.size(file.path), :<, 100.kilobytes

    import, cost = measured { read_now(file) }
    assert_equal [ "refused", "The file has more than 200 columns. A table can take 200 fields from one file." ], [ import.state, import.message ]
    assert_quick "the XFD workbook", cost
  end

  test "a workbook declaring millions of shared strings is refused before one is read, and the upload request reads none of them" do
    file = uploaded(xlsx([ [ "Name" ] ], extra: { "xl/sharedStrings.xml" => shared_strings(declared: true) }), "strings.xlsx")
    import, took = nil, nil
    took = seconds { import = Import.upload(members(:owner), parent: nil, file: file) }
    assert_equal "reading", import.state
    assert_operator took, :<, QUICK, "the request only checks and keeps the file"

    _, cost = measured { perform_enqueued_jobs(only: ImportReadJob) }
    assert_equal [ "refused", true ], [ import.reload.state, import.message.include?("more than 500,000 different texts") ]
    assert_quick "declared shared strings", cost
  end

  test "a workbook understating its shared strings is stopped at the limit as they are read" do
    file = uploaded(xlsx([ [ "Name" ] ], extra: { "xl/sharedStrings.xml" => shared_strings(declared: false) }), "strings.xlsx")
    import, cost = measured { read_now(file) }
    assert_equal [ "refused", true ], [ import.state, import.message.include?("more than 500,000 different texts") ]
    limit = Import::Xlsx::MAXIMUM_SHARED_STRINGS * "<si><t>s</t></si>".bytesize
    assert_in_delta limit, cost[:bytes], QUICK_BYTES, "the part is 2,000,000 strings; it is read to the limit and no further"
    assert_operator cost[:seconds], :<, STREAMED
  end

  test "a line of ten million commas is refused at its 201st cell" do
    file = uploaded("," * 10_000_000)
    import, cost = measured { read_now(file) }
    assert_equal "The file has more than 200 columns. A table can take 200 fields from one file.", import.message
    assert_quick "ten million commas", cost
  end

  test "another header row is worked out from what the read kept, without the file" do
    import = upload_import("Jobs for March\nCode,Name,Qty\nA1,Roof,3\nA2,Gate,4\nA3,Deck,5\nA4,Shed,6\nA5,Porch,7\n")
    import.file.purge
    assert_empty import.reload.change("header" => "2").reject { it.include?("dates") }
    assert_equal %w[Code Name Qty], import.columns.map { it["name"] }
    assert_equal "number", import.columns.last["type"], "Qty's guess no longer counts the header's own text"
  end

  test "a field named like a formula goes out neutralised in every column of the report" do
    import = import_now("Name,=HYPERLINK(\"http://evil\")\nRoof,lots\n", choices: { "columns" => { "1" => { "type" => "number" } } })
    line = CSV.parse(import.report_csv.delete_prefix("﻿")).second
    assert_equal [ "2", "'=HYPERLINK(\"http://evil\")", "lots", "'=HYPERLINK(\"http://evil\") is not a number: write it like 1234.5 or 1,234.5." ], line
  end

  test "a guessed select takes values with double spaces, and names its choices as they are squished" do
    import = import_now("Name,Status\nRoof,Open  now\nGate,Done\nDeck,Open  now\nShed,Done\n")
    assert_equal "single_select", import.table.fields.find_by(name: "Status").type
    assert_equal 0, import.refused_count, import.report.inspect
    assert_equal [ "Open now", "Done" ], import.table.fields.find_by(name: "Status").value_type.choices.map { it["name"] }
    assert_equal "Open now", imported(import.table)["Roof"]["Status"]
  end

  test "a header row of empty names is kept, and its fields are named Field 1, Field 2" do
    import = upload_import(",,\nRoof,1,x\nGate,2,y\n")
    assert_equal [ "Field 1", "Field 2", "Field 3" ], import.columns.map { it["name"] }
    assert_equal 2, import.row_count
  end

  test "lines may end in CRLF, LF and CR in one file" do
    import = import_now("Name,Qty\r\nRoof,1\r\nGate,2\nDeck,3\rShed,4\n")
    assert_equal %w[Roof Gate Deck Shed], imported(import.table).keys
  end

  test "a workbook without styles is read, its dates stay numbers, and the preview says so" do
    content = xlsx([ [ "Name", "Due" ], [ "Roof", Date.new(2026, 3, 4) ] ], extra: { "xl/styles.xml" => nil })
    import = upload_import(content, "plain.xlsx")
    assert_equal "preview", import.state, import.message
    assert_not import.dates_read?
    assert_equal [ "Roof", "46085" ], import.preview_rows.first.last
  end

  test "a binary file named .csv is refused as not text, in the upload" do
    error = assert_raises(Import::Refused) { Import.upload(members(:owner), parent: nil, file: uploaded(Random.bytes(4_000), "photo.csv")) }
    assert_equal "The file is not text, so it cannot be read as CSV.", error.message
    assert_equal 0, Import.count
  end

  test "a valid workbook with a huge cell is refused with a sentence about the cell, not as unreadable" do
    huge_sheet = ->(zip) do
      zip.write(%(<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>))
      zip.write(%(<row r="1"><c r="A1" t="inlineStr"><is><t>Name</t></is></c></row>))
      zip.write(%(<row r="2"><c r="A2" t="inlineStr"><is><t>))
      110.times { zip.write("a" * 100_000) } # 11 MB inline text node, under MAXIMUM_EXPANDED
      zip.write(%(</t></is></c></row></sheetData></worksheet>))
    end
    file = uploaded(xlsx([ [ "Name" ] ], extra: { "xl/worksheets/sheet1.xml" => huge_sheet }), "huge-cell.xlsx")
    import, cost = measured { read_now(file) }
    assert_equal "refused", import.state
    assert_match(/cell.*more text/i, import.message)
    assert_quick "huge inline cell", cost, bytes: 10.megabytes + QUICK_BYTES # libxml2 stops at 10 MB of one text
  end

  test "a workbook cell over MAXIMUM_CELL is capped at MAXIMUM_CELL characters" do
    long_text = "b" * (Import::Xlsx::MAXIMUM_CELL + 5_000)
    rows = %(<row r="1"><c r="A1" t="inlineStr"><is><t>Name</t></is></c></row>) +
           %(<row r="2"><c r="A2" t="inlineStr"><is><t>#{long_text}</t></is></c></row>)
    file = uploaded(xlsx([ [ "Name" ] ], extra: { "xl/worksheets/sheet1.xml" => sheet(rows) }), "long-cell.xlsx")
    read = []
    Import::Xlsx.new(file.path).each_row(columns: 10) { |row| read << row }
    assert_equal Import::Xlsx::MAXIMUM_CELL, read.second.last.first.length
  end

  private
    def read_now(file)
      import = Import.upload(members(:owner), parent: nil, file: file)
      perform_enqueued_jobs(only: ImportReadJob)
      import.reload
    end

    # 2,000,000 one-letter shared strings, built as the zip is written;
    # declared: whether the part says how many it holds.
    def shared_strings(declared:)
      ->(zip) do
        counts = declared ? %( count="2000000" uniqueCount="2000000") : ""
        zip.write(%(<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"#{counts}>))
        2_000.times { zip.write("<si><t>s</t></si>" * 1_000) }
        zip.write("</sst>")
      end
    end

    def assert_quick(what, cost, bytes: QUICK_BYTES)
      puts "#{what}: #{cost}" if ENV["SHOW_TIMES"]
      assert_operator cost[:objects], :<, QUICK_OBJECTS, "#{what} made #{cost[:objects]} objects"
      assert_operator cost[:bytes], :<, bytes, "#{what} inflated #{cost[:bytes]} bytes"
      assert_operator cost[:seconds], :<, QUICK, "#{what} took #{cost[:seconds].round(2)} s"
    end

    def sheet(rows) = %(<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>#{rows}</sheetData></worksheet>)

    # [what the block answers, what it cost: { seconds:, objects:, bytes: }]
    def measured
      result = nil
      objects = took = nil
      bytes = inflated do
        before = GC.stat(:total_allocated_objects)
        took = seconds { result = yield }
        objects = GC.stat(:total_allocated_objects) - before
      end
      [ result, { seconds: took, objects: objects, bytes: bytes } ]
    end

    # The bytes the block inflates from a workbook's parts.
    def inflated
      bytes = 0
      counting = Struct.new(:io, :count) do
        def read(*) = io.read(*).tap { |part| count.call(part.bytesize) if part }
      end
      real = Import::Xlsx::Buffered.method(:new)
      Import::Xlsx::Buffered.define_singleton_method(:new) { |io| real.call(counting.new(io, ->(size) { bytes += size })) }
      yield
      bytes
    ensure
      Import::Xlsx::Buffered.singleton_class.remove_method(:new)
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end
end
