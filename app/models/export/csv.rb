require "csv"

# CSV as datum writes it (M13): UTF-8 with a byte order mark, so Excel opens
# it with the right characters, and every value that a spreadsheet could read
# as a formula made harmless. A value that begins with =, +, -, @, a tab or a
# carriage return gets a single quote in front, so opening the file cannot run
# it; a plain number (-12.5) is left as it is, since it cannot be a formula
# and should stay a number.
module Export::Csv
  BOM = "\uFEFF".freeze
  FORMULA_START = /\A[=+\-@\t\r]/
  PLAIN_NUMBER = /\A-?\d+(?:\.\d+)?\z/

  def self.safe(value)
    text = value.to_s
    text.match?(FORMULA_START) && !text.match?(PLAIN_NUMBER) ? "'#{text}" : text
  end

  def self.line(cells) = CSV.generate_line(cells.map { safe(it) }, quote_empty: false)
end
