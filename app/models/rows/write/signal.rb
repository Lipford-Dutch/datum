# Part of Rows::Write: the small JSON signal a write sends on its table's
# stream once the outermost transaction commits ({ event, row, changed, by }),
# the same for every member; the grid reads anything more through Access.
# A write to many rows sends one signal naming them all ({ event, rows,
# changed, by }, changed being what every one of them now holds, or nothing).
class Rows::Write::Signal
  def initialize(table, event, fields:, by:, row: nil, rows: nil, changed: {})
    # One row reads like any single write; a new row's values are its change.
    if rows&.one?
      row = rows.first
      changed = row.values if event == :created
      rows = nil
    end
    by_key = fields.index_by(&:key)
    json = changed.to_h { |key, value| [ key, by_key[key]&.value_type&.json(value) ] }
    @table = table
    @payload = { event: event, row: row&.id, by: by&.id, changed: json }
    @payload[:rows] = rows.map(&:id) if rows
  end

  def send_after_commit
    stream = Rows::Write.stream(@table)
    payload = @payload
    ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
  end
end
