# Clears a large selection of a view's grid (Rows::Clear) away from the
# request, telling the table's stream how far it has got ({ event:
# "clearing", job, done, total }) and how many values it cleared at the end
# ({ event: "cleared", job, count }). Small signals, the same for everyone;
# the member's grid knows its own job by its token.
class ClearCellsJob < ApplicationJob
  queue_as :default

  def perform(member, view, ranges, keys, token)
    stream = Rows::Write.stream(view.table)
    say = ->(payload) { ActionCable.server.broadcast(stream, payload.merge(job: token, by: member.id)) }
    clear = Rows::Clear.new(member, view)
    ids = clear.ids(ranges)
    count = clear.call(ids, keys) { |done| say.({ event: "clearing", done: done, total: ids.size }) }
    say.({ event: "cleared", count: count })
  rescue Access::Denied
    say.({ event: "cleared", count: 0, error: "You can no longer change this table." })
  end
end
