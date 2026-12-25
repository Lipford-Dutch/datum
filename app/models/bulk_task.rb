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
# Import::Run for "import", Tables::Duplicate::Rows for "duplicate"). A kind may also answer finish (after its last
# chunk, before the task is done; it must be safe to do twice) and
# self.after_stop (as the task stops, in the same transaction). Every change of state
# goes out as { event: "task", task } on the table's stream.
class BulkTask < ApplicationRecord
  KINDS = { "clear" => "Rows::Clear", "recalculate" => "Rows::Recalculation", "link" => "Rows::LinkChanges", "import" => "Import::Run",
            "bulk_edit" => "Rows::BulkEdit", "bulk_trash" => "Rows::BulkTrash", "duplicate" => "Tables::Duplicate::Rows" }.freeze
  STATES = %w[queued running done stopped].freeze
  CHUNK = 200
  # A task left queued or running this long, with no progress, was lost
  # (its process ended): asking for it starts it again from where it was.
  STALE = 1.minute
  # One job at a time works on a task: the one holding its lease, taken in one
  # conditional update and renewed with each chunk. A lease not renewed this
  # long ended with its process. Longer than STALE, since a chunk may be slow.
  LEASE = 10.minutes

  belongs_to :table, class_name: "Page"
  belongs_to :member

  attribute :items, :json, default: -> { [] }
  attribute :options, :json, default: -> { {} }

  scope :unfinished, -> { where(state: %w[queued running]) }
  # Those whose work was lost: no progress for STALE, and no job holding the lease.
  scope :lost, -> { unfinished.where(updated_at: ...STALE.ago).unleased }
  # Where a task has got, without the work it holds: items and options can
  # name thousands of rows, and a read of the task needs neither.
  scope :progress, -> { select(column_names - %w[items options]) }
  scope :unleased, -> { where(lease_token: nil).or(where(leased_at: ...LEASE.ago)) }

  validates :kind, inclusion: { in: KINDS.keys }
  validates :state, inclusion: { in: STATES }

  after_create_commit { ActiveSupport::IsolatedExecutionState[:bulk_tasks_started]&.push(self) }

  def self.start(kind:, table:, member:, items:, options: {})
    create!(kind: kind, table: table, member: member, items: items, options: options, total: items.size).tap(&:enqueue)
  end

  # The tasks made (and committed) while the block runs, however deep in the
  # write they start, added to started, which has them even when the block
  # raises: what an API answer names (Api::Base#with_tasks).
  def self.collecting(started)
    outer = ActiveSupport::IsolatedExecutionState[:bulk_tasks_started]
    ActiveSupport::IsolatedExecutionState[:bulk_tasks_started] = started
    yield
  ensure
    ActiveSupport::IsolatedExecutionState[:bulk_tasks_started] = outer
  end

  # Queues the rest of the work (all of it, the first time). updated_at moves
  # even for a task already queued, so a lost one is picked up once.
  def enqueue
    update!(state: "queued", message: nil, updated_at: Time.current)
    announce
    BulkTaskJob.perform_later(self)
  end

  # Does the rest, CHUNK items at a time, unless another job is doing it.
  # Raises what the work raises; the job retries, and each retry carries on
  # from done.
  def run
    token = SecureRandom.hex(16)
    return unless take_lease(token)

    begin
      work_through(token)
    ensure
      release_lease(token)
    end
  end

  # For a server starting: whatever held a lease is gone.
  def self.release_leases = unfinished.update_all(lease_token: nil, leased_at: nil)

  # #134: set once this process's job worker has been asked to stop
  # (config/initializers/solid_queue_stop.rb). A task then stops between
  # chunks and gives its lease up, so the next server goes on with it at once.
  STOPPING = Concurrent::AtomicBoolean.new(false)

  def self.stopping! = STOPPING.make_true

  def self.stopping? = STOPPING.true?

  # It cannot go on (no longer allowed, or failing every time): it says so
  # in the kind's words, and may be asked to go on later (enqueue; no job
  # takes a stopped task). Not while another job holds the lease, which will
  # finish or stop it itself, nor once it is over. It stops with its kind's
  # clean-up (after_stop) or not at all: when that fails the task is left as it
  # was, for the job's retry, or ResumeTasksJob, to come to it again.
  def stop(reason = nil)
    return unless self.class.exists?(id) # its table was deleted for good

    reload
    work = KINDS.fetch(kind).constantize
    self.class.transaction do
      stopped = self.class.unfinished.unleased.where(id: id)
        .update_all(state: "stopped", message: work.stopped_message(self, reason), updated_at: Time.current) == 1
      reload
      next unless stopped

      announce
      work.after_stop(self) if work.respond_to?(:after_stop)
    end
  end

  def finished? = state == "done"

  # For every read of a task, once the reader is known to be allowed: one
  # that was lost (stale?) is started again from where it was. Asked again
  # inside the transaction: it may have stopped, or gone on, since it was read.
  # Answers the task as it is now, with the columns this one was read with.
  def picked_up
    return self unless stale?

    self.class.transaction do
      self.class.uncached do
        now = self.class.select(attribute_names).find_by(id: id) || self
        now.enqueue if now.stale?
        now
      end
    end
  end

  def stale? = state.in?(%w[queued running]) && updated_at < STALE.ago && !leased?

  def leased? = lease_token.present? && leased_at > LEASE.ago

  def as_json(*)
    { id: id, kind: kind, state: state, done: done, total: total, count: count, message: message, by: member_id }
  end

  private
    def work_through(token)
      update!(state: "running")
      announce
      work = KINDS.fetch(kind).constantize.new(self)
      while done < total
        chunk = items[done, CHUNK]
        return unless renew_lease(token)

        changed = work.call(chunk)
        return unless renew_lease(token) # it took so long that another job has the task now

        update!(done: done + chunk.size, count: count + changed)
        announce
        return if self.class.stopping? # the lease goes in run's ensure
      end
      return unless renew_lease(token)

      work.finish if work.respond_to?(:finish)
      update!(state: "done")
      announce
    end

    # Answers whether it did; the task is then read again, as another job may
    # have moved it on since.
    def take_lease(token)
      taken = self.class.unleased.where(id: id).where.not(state: %w[done stopped])
        .update_all(lease_token: token, leased_at: Time.current) == 1
      reload if taken
      taken
    end

    def renew_lease(token) = self.class.where(id: id, lease_token: token).update_all(leased_at: Time.current) == 1

    def release_lease(token)
      self.class.where(id: id, lease_token: token).update_all(lease_token: nil, leased_at: nil)
    rescue ActiveRecord::StatementInvalid => error
      Rails.logger.error("Could not release the lease of task #{id}, which ends by itself: #{error.message}")
    end

    def announce
      payload = { event: "task", task: as_json }
      stream = Rows::Write.stream(table)
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
    end
end
