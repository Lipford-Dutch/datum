# A cell of an imported file as the value submitted to its field: blank as
# nothing, a date in the column's order (Import::Guess.date) as the stored
# form, anything else as the text it is. The field's type then casts it
# (Rows::Write), and refuses what does not fit with its own sentence. A date
# that does not read in the column's order is passed on as written, so its
# refusal quotes it.
#
# Text is never read as a formula: a cell starting with =, +, - or @ is
# stored as the text it is (or refused by a number field like any text).
module Import::Cells
  def self.value(raw, column)
    text = raw.to_s
    return nil if text.strip.empty?

    case column["type"]
    when "date" then Import::Guess.date(text, column["date_format"].presence || "ymd") || text
    else text
    end
  end
end
