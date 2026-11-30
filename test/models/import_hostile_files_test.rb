require "test_helper"

# Round 1 of the edge-case pass on M13's import: hostile and careless files.
# Every limit holds while the file is read, in the background; the upload
# request only keeps the file.
class ImportHostileFilesTest < ActiveSupport::TestCase
  MEMORY_BOUND = 150.megabytes
  TIME_BOUND = 3.0 # seconds, generous for a busy machine

  test "a small workbook whose cells sit at the last column is refused at the first such cell, in little memory and time" do
    rows = Array.new(10_000) { |i| %(<row r="#{i + 1}"><c r="XFD#{i + 1}" t="inlineStr"><is><t>x</t></is></c></row>) }.join
    content = xlsx([ [ "Name" ] ], extra: { "xl/worksheets/sheet1.xml" => sheet(rows) })
    assert_operator content.bytesize, :<, 100.kilobytes

    import, grown, took = measured { upload_import(content, "wide.xlsx") }
    assert_equal [ "refused", "The file has more than 200 columns. A table can take 200 fields from one file." ], [ import.state, import.message ]
    assert_operator grown, :<, MEMORY_BOUND, "grew #{grown / 1.megabyte} MB"
    assert_operator took, :<, TIME_BOUND
  end

  test "a workbook of millions of shared strings is refused while they are read, and the upload request reads none of them" do
    strings = ->(zip) do
      zip.write(%(<?xml version="1.0"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">))
      2_000.times { zip.write("<si><t>s</t></si>" * 1_000) }
      zip.write("</sst>")
    end
    content = xlsx([ [ "Name" ] ], extra: { "xl/sharedStrings.xml" => strings })

    import, took = nil, nil
    took = seconds { import = Import.upload(members(:owner), parent: nil, file: uploaded(content, "strings.xlsx")) }
    assert_equal "reading", import.state
    assert_operator took, :<, 1.0, "the request only checks and keeps the file"

    _, grown, took = measured { perform_enqueued_jobs(only: ImportReadJob) }
    import.reload
    assert_equal "refused", import.state
    assert_includes import.message, "more than 500,000 different texts"
    assert_operator grown, :<, MEMORY_BOUND, "grew #{grown / 1.megabyte} MB"
    assert_operator took, :<, TIME_BOUND * 4 # half a million strings read and dropped: about 2 s alone, more beside a busy suite
  end

  test "a line of ten million commas is refused at its 201st cell" do
    import, grown, took = measured { upload_import("," * 10_000_000) }
    assert_equal "The file has more than 200 columns. A table can take 200 fields from one file.", import.message
    assert_operator grown, :<, MEMORY_BOUND, "grew #{grown / 1.megabyte} MB"
    assert_operator took, :<, TIME_BOUND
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

  private
    def sheet(rows) = %(<?xml version="1.0"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>#{rows}</sheetData></worksheet>)

    # [what the block answers, how much the process grew, seconds taken]
    def measured
      GC.start
      before = rss
      result = nil
      took = seconds { result = yield }
      [ result, rss - before, took ]
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end

    # This process's resident memory in bytes (Linux, then macOS).
    def rss
      status = File.read("/proc/self/status") if File.exist?("/proc/self/status")
      kilobytes = status ? status[/VmRSS:\s+(\d+)/, 1] : `ps -o rss= -p #{Process.pid}`
      kilobytes.to_i * 1024
    end
end
