require "zip"

# Files to import, made in the test (no binary fixtures): CSV text in any
# encoding, and minimal .xlsx workbooks written with rubyzip. import_now
# uploads, starts and runs an import through Import, as the controllers do.
module ImportTestHelper
  def self.included(base)
    base.teardown { @import_dirs&.each { FileUtils.rm_rf(it) } }
  end

  # An uploaded file holding content, named name, in a temporary folder
  # removed after the test.
  def uploaded(content, name = "jobs.csv")
    dir = Dir.mktmpdir("datum-import-test")
    (@import_dirs ||= []) << dir
    path = File.join(dir, name)
    File.binwrite(path, content)
    Rack::Test::UploadedFile.new(path, "application/octet-stream", true, original_filename: name)
  end

  # Uploads content and reads it in the background, as the app does.
  def upload_import(content, name = "jobs.csv", member: members(:owner), parent: nil, table: nil)
    import = Import.upload(member, parent: parent, table: table, file: uploaded(content, name))
    perform_enqueued_jobs(only: ImportReadJob)
    import.reload
  end

  # Uploads content, reads it, applies choices, starts it and runs its task.
  def import_now(content, name = "jobs.csv", member: members(:owner), parent: nil, choices: nil)
    import = upload_import(content, name, member: member, parent: parent)
    assert_equal "preview", import.state, import.message
    assert_empty import.change(choices), "the import's choices are refused" if choices
    import.start!
    perform_enqueued_jobs(only: BulkTaskJob)
    import.reload
  end

  # The table's rows as { title => { field name => text } }, in order.
  def imported(table)
    fields = table.fields.reload.to_a
    table.live_rows.order(:position, :id).to_a.to_h do |row|
      [ row.title, fields.reject(&:primary?).to_h { [ it.name, it.value_type.format(it.value_type.read(row)) ] } ]
    end
  end

  # A workbook with one sheet of rows (strings, numbers, true/false, dates,
  # or [:formula, "SUM(A1)", cached value]). Strings are inline. extra:
  # parts to add or replace ({ name => content or ->(zip) }); a nil content
  # leaves that part out.
  def xlsx(rows, extra: {})
    buffer = Zip::OutputStream.write_buffer do |zip|
      {
        "[Content_Types].xml" => %(<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>),
        "_rels/.rels" => %(<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>),
        "xl/workbook.xml" => %(<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Jobs" sheetId="1" r:id="rId1"/></sheets></workbook>),
        "xl/_rels/workbook.xml.rels" => %(<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>),
        "xl/styles.xml" => %(<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="0"/><cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="14" applyNumberFormat="1"/></cellXfs></styleSheet>),
        "xl/worksheets/sheet1.xml" => sheet_xml(rows)
      }.merge(extra).compact.each do |name, content|
        zip.put_next_entry(name)
        content.respond_to?(:call) ? content.call(zip) : zip.write(content)
      end
    end
    buffer.string
  end

  private
    def sheet_xml(rows)
      body = rows.each_with_index.map do |cells, r|
        "<row r=\"#{r + 1}\">" + cells.each_with_index.map { |value, c| cell_xml("#{("A".ord + c).chr}#{r + 1}", value) }.join + "</row>"
      end.join
      %(<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>#{body}</sheetData></worksheet>)
    end

    def cell_xml(ref, value)
      case value
      when nil then ""
      when Array then %(<c r="#{ref}"><f>#{value[1].encode(xml: :text)}</f><v>#{value[2]}</v></c>)
      when :date then raise ArgumentError
      when Date then %(<c r="#{ref}" s="1"><v>#{(value - Date.new(1899, 12, 30)).to_i}</v></c>)
      when Numeric then %(<c r="#{ref}"><v>#{value}</v></c>)
      when true, false then %(<c r="#{ref}" t="b"><v>#{value ? 1 : 0}</v></c>)
      else %(<c r="#{ref}" t="inlineStr"><is><t>#{value.to_s.encode(xml: :text)}</t></is></c>)
      end
    end
end

ActiveSupport.on_load(:active_support_test_case) do
  include ImportTestHelper
  include ActiveJob::TestHelper
end
