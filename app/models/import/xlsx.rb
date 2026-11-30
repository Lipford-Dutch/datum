# An Excel workbook's first sheet, as rows of text, read with the xsv gem:
# cell values only, as the workbook last saved them. No formula is worked out,
# no macro runs and no external link is followed: a formula's cell gives the
# value Excel stored for it, and anything else in the file is never read.
#
# An .xlsx is a zip, and a small one can expand to a great deal: before
# anything is read, the sizes its entries declare are added up and a file
# expanding past MAXIMUM_EXPANDED, or holding more than MAXIMUM_ENTRIES, is
# refused. rubyzip then stops any entry that inflates past the size it
# declared (Zip.validate_entry_sizes), so a lying size is caught too.
class Import::Xlsx
  MAXIMUM_EXPANDED = 100.megabytes
  MAXIMUM_ENTRIES = 1_000

  def initialize(path)
    @path = path
  end

  # At most limit rows of the first sheet.
  def rows(limit)
    check_expanded_size!
    Zip.validate_entry_sizes = true
    Xsv.open(@path) do |workbook|
      sheet = workbook.sheets.first or raise Import::Refused, "The workbook has no sheets."
      rows = []
      sheet.each_row do |row|
        rows << row.map { text(it) }
        break if rows.size >= limit
      end
      rows
    end
  rescue Zip::Error, Xsv::Error, Xsv::AssertionFailed, NoMethodError, ArgumentError, TypeError
    raise Import::Refused, "The file could not be read as an Excel workbook (.xlsx)."
  end

  private
    def check_expanded_size!
      Zip::File.open(@path) do |zip|
        entries = zip.entries
        raise Import::Refused, "The workbook holds too many parts to read." if entries.size > MAXIMUM_ENTRIES

        expanded = entries.sum { it.size.to_i }
        if expanded > MAXIMUM_EXPANDED
          raise Import::Refused, "The workbook expands to more than #{MAXIMUM_EXPANDED / 1.megabyte} MB. Save it as CSV, or split it, and try again."
        end
      end
    end

    # A cell as text: dates as YYYY-MM-DD (with the time when it has one),
    # numbers in plain digits to 15 significant digits, ticks as TRUE or FALSE.
    def text(value)
      case value
      when nil then ""
      when DateTime, Time then value.strftime(value.hour.zero? && value.min.zero? && value.sec.zero? ? "%Y-%m-%d" : "%Y-%m-%d %H:%M:%S")
      when Date then value.iso8601
      when true then "TRUE"
      when false then "FALSE"
      when Float then float(value)
      when Integer, BigDecimal then value.to_s
      else value.to_s
      end
    end

    def float(value)
      return value.to_s unless value.finite?

      BigDecimal(format("%.15g", value)).then { it.frac.zero? ? it.to_i.to_s : it.to_s("F") }
    end
end
