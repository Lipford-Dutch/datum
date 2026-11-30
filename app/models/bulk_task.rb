# Work too big for one request, done a chunk at a time in BulkTaskJob. It
# keeps what it was asked to do, captured when the member confirmed it
# (items, in order, and options), how far it has got (done of total) and
# what came of it (count, and a message when it stopped). Progress is saved
# after each chunk, so a retry, a restart or a member asking it to go on
# carries on from there instead of starting over; a kind's chunks must be
# safe to do twice (a chunk done just before a crash is done again).
#
# Each kind is a class in KINDS, made with the task, that does one chunk of
# items and answers how much it changed, and words its own messages
# (Rows::Clear for "clear", Rows::Recalculation for "recalculate",
# Import::Run for "import"). A kind may also answer finish (after its last
# chunk, before the task is done; it must be safe to do twice) and
# self.after_stop (once the task has stopped for good). Every change of state
# goes out as { event: "task", task } on the table's stream.
class BulkTask < ApplicationRecord
  KINDS = { "clear" => "Rows::Clear", "recalculate" => "Rows::Recalculation", "link" => "Rows::LinkChanges", "import" => "Import::Run" }.freeze
  STATES = %w[queued running done stopped].freeze
  CHUNK = 200
  # A task left queued or running this long, with no progress, was lost
  # (its process ended): asking for it starts it again from where it was.
  STALE = 1.minute

  belongs_to :table, class_name: "Page"
  belongs_to :member

  attribute :items, :json, default: -> { [] }
  attribute :options, :json, default: -> { {} }

  validates :kind, inclusion: { in: KINDS.keys }
  validates :state, inclusion: { in: STATES }

  def self.start(kind:, table:, member:, items:, options: {})
    create!(kind: kind, table: table, member: member, items: items, options: options, total: items.size).tap(&:enqueue)
  end

  # Queues the rest of the work (all of it, the first time).
  def enqueue
    update!(state: "queued", message: nil)
    announce
    BulkTaskJob.perform_later(self)
  end

  # Does the rest, CHUNK items at a time. Raises what the work raises; the
  # job retries, and each retry carries on from done.
  def run
    return if state == "done"

    update!(state: "running")
    announce
    work = KINDS.fetch(kind).constantize.new(self)
    while done < total
      chunk = items[done, CHUNK]
      changed = work.call(chunk)
      update!(done: done + chunk.size, count: count + changed)
      announce
    end
    work.finish if work.respond_to?(:finish)
    update!(state: "done")
    announce
  end

  # It cannot go on (no longer allowed, or failing every time): it says so
  # in the kind's words, and may be asked to go on later.
  def stop(reason = nil)
    work = KINDS.fetch(kind).constantize
    update!(state: "stopped", message: work.stopped_message(self, reason))
    announce
    work.after_stop(self) if work.respond_to?(:after_stop)
  end

  def finished? = state == "done"

  def stale? = state.in?(%w[queued running]) && updated_at < STALE.ago

  def as_json(*)
    { id: id, kind: kind, state: state, done: done, total: total, count: count, message: message, by: member_id }
  end

  private
    def announce
      payload = { event: "task", task: as_json }
      stream = Rows::Write.stream(table)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
    end
end
