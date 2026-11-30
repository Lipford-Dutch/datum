# Part of Rows::Write: the small JSON signal a write sends on its table's
# stream once the outermost transaction commits ({ event, row, changed, by }),
# the same for every member; the grid reads anything more through Access.
# A write to many rows sends one signal naming them all ({ event, rows,
# changed, by }, changed being what every one of them now holds, or nothing).
#
# Values that come from another table (a link's rows, a lookup, a rollup, a
# formula reading them) are not in it, since not every member who hears it
# may see that table: reread: true asks the grid to read the row again,
# through Access.
class Rows::Write::Signal
  def initialize(table, event, fields:, by:, row: nil, rows: nil, changed: {})
    # One row reads like any single write; a new row's values are its change.
    if rows&.one?
      row = rows.first
      changed = row.values if event == :created
      rows = nil
    end
    by_key = fields.index_by(&:key)
    shown, foreign = changed.partition { |key, _| !foreign?(table, fields, by_key[key]) }
    json = shown.to_h { |key, value| [ key, by_key[key]&.value_type&.json(value) ] }
    @table = table
    @payload = { event: event, row: row&.id, by: by&.id, changed: json }
    @payload[:reread] = true if foreign.any?
    @payload[:rows] = rows.map(&:id) if rows
  end

  def send_after_commit
    stream = Rows::Write.stream(@table)
    payload = @payload
    ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
  end

  private
    def foreign?(table, fields, field)
      return false unless field
      return true if field.type.in?(%w[link lookup rollup])

      field.type == "formula" && (@plan ||= Computed::Plan.new(table, fields)).foreign?(field.key)
    end
end
