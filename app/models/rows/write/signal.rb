# Part of Rows::Write: the small JSON signal a write sends on its table's
# stream once the outermost transaction commits ({ event, row, changed, by }),
# the same for every member; the grid reads anything more through Access.
class Rows::Write::Signal
  def initialize(table, event, row:, fields:, changed:, by:)
    by_key = fields.index_by(&:key)
    @table = table
    @payload = { event: event, row: row&.id, by: by&.id,
                 changed: changed.to_h { |key, value| [ key, by_key[key]&.value_type&.json(value) ] } }
  end

  def send_after_commit
    stream = Rows::Write.stream(@table)
    payload = @payload
    ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
  end
end
