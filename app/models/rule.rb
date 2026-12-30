# A built-in automation on one table (M12): one trigger and one action, no
# branching. Anything larger leaves through the "call a webhook" action.
#
# Triggers (trigger, with trigger_settings):
#   created  a row is added.
#   changed  a field changes to a value: { field, op, value }, an operator
#            the field's type declares for filters (Rules::Condition). It
#            fires on the write that makes the condition true, not on later
#            writes that keep it true.
#   date     a date arrives: { field, offset } (days; negative is before),
#            checked by RuleDatesJob, once per row per date value
#            (RuleDate remembers what fired).
# Actions (action, with action_settings):
#   set_field  { field, value }: a field of the same row, through Rows::Write
#              as the rule (Rules::Actions::SetField).
#   notify     { member } or { person_field }, and a message with {Field}
#              values (Rules::Actions::Notify, through Notifier).
#   webhook    { url, allow_private }, signed with the rule's own secret,
#              through M11's delivery machinery (Rules::Actions::Webhook).
#              With calls_held (set by Datum::Restore) its runs call nothing
#              until Rules::Edit#resume_calls.
#
# Rules are made and changed only through Rules::Edit, by members who may
# edit the table. The write path (Rules::Fire) queues runs; RunRulesJob
# drains them, one job per rule, through Rules::Runner.
class Rule < ApplicationRecord
  TRIGGERS = %w[created changed date].freeze
  ACTIONS = %w[set_field notify webhook].freeze
  NAME_MAXIMUM = 100
  # A chain of rules setting each other off stops past this depth.
  MAX_DEPTH = 5
  # A rule that fails this many times in a row is switched off.
  FAILURES_TO_STOP = 20
  RUNS_PER_HOUR = 10_000 # the default rate limit; each rule has its own
  RUNS_PER_HOUR_RANGE = 1..100_000
  DRAIN_LEASE = 10.minutes # a drain job not heard from this long ended with its process

  belongs_to :table, class_name: "Page"
  belongs_to :created_by, class_name: "Member"
  has_many :runs, class_name: "RuleRun", dependent: :delete_all

  attribute :trigger_settings, :json, default: -> { {} }
  attribute :action_settings, :json, default: -> { {} }

  validates :name, length: { maximum: NAME_MAXIMUM }
  validates :trigger, inclusion: { in: TRIGGERS }
  validates :action, inclusion: { in: ACTIONS }

  scope :switched_on, -> { where(enabled: true) }

  attr_reader :secret

  def secret=(text)
    @secret = text
    self.secret_ciphertext = text && Webhooks::Secrets.encrypt(text)
  end

  # Whether its webhook calls wait for "Turn calls back on". The mark stays
  # through a change of action, so it holds again if the rule calls a webhook again.
  def calls_held? = action == "webhook" && action_settings["calls_held"] == true

  # Who may turn them on again, of the members who may edit the table: as for
  # a webhook (Webhook#changeable_by?), one that may reach private addresses
  # is an owner's.
  def calls_resumable_by?(member) = action_settings["allow_private"] != true || member.owner?

  def signing_secret = @secret || (secret_ciphertext && Webhooks::Secrets.decrypt(secret_ciphertext))

  # The table's fields by key, read once per rule object.
  def fields_by_key = @fields_by_key ||= Field.where(table_id: table_id).index_by(&:key)

  def reload(*)
    @fields_by_key = nil
    super
  end

  def trigger_field = fields_by_key[trigger_settings["field"]]

  def action_field = fields_by_key[action_settings[action == "notify" ? "person_field" : "field"]]

  # The keys of every field this rule names: its condition or date, the
  # field it sets or reads a person from, and those in its message.
  def field_keys
    keys = [ trigger_settings["field"], action_settings["field"], action_settings["person_field"] ]
    keys += Rules::Message.keys(action_settings["message"]) if action == "notify"
    keys.compact.uniq
  end

  def condition = Rules::Condition.new(trigger_field, trigger_settings["op"], trigger_settings["value"])

  # In plain words; for a reader (access), without values they may not see.
  def sentence(access: nil) = Rules::Sentence.new(self, access: access).to_s

  # What the rule is called wherever it is named (its screens, the change
  # log, a notification, a webhook's payload): the name a member typed, in
  # their own words, or else the sentence built for the reader (access), so
  # a value they may not see is never in it. A name is never made from the
  # settings and stored.
  def label(access: nil) = name.presence || sentence(access: access)

  # What stops it from running as it is, as sentences: what switching it on
  # again would refuse (the thing that broke it is still broken).
  def problems_now
    problems = []
    problems << "#{created_by.label}, who made this rule, is deactivated. Save the rule's settings to make it yours." unless created_by.active?
    problems << "A field this rule names was deleted. Change the rule to choose another." if (field_keys - fields_by_key.keys).any?
    Member.where(id: member_ids - [ created_by_id ]).reject(&:active?).each do |gone|
      problems << "#{gone.label}, whom it names, is deactivated. Choose another member."
    end
    problems + value_problems
  end

  # Every member it names: who made it, whom it notifies, and a person it
  # sets a person field to or compares one with.
  def member_ids
    ids = [ created_by_id ]
    ids << action_settings["member"] if action == "notify"
    ids << action_settings["value"] if action == "set_field" && action_field&.type == "person"
    ids += Array(trigger_settings["value"]) if trigger == "changed" && trigger_field&.type == "person"
    ids.compact.select { it.is_a?(Integer) }.uniq
  end

  # The version of its settings, as the rule form names it: updated_at to the
  # microsecond. Runs and their counters leave it alone; a change of
  # settings, or switching on or off, moves it.
  def version = (updated_at.to_r * 1_000_000).to_i.to_s

  # Switched off by datum (or a member), with the sentence saying why.
  def switch_off!(reason)
    update!(enabled: false, disabled_reason: reason.to_s.truncate(250))
    runs.where(state: "queued").update_all(state: "skipped", message: "Not run: the rule was switched off.", updated_at: Time.current)
  end

  # A date rule watches dates from now on, so dates that came while it was
  # off do not all fire at once.
  def switch_on!
    update!(enabled: true, disabled_reason: nil, failures_in_a_row: 0, watch_from: Time.current)
  end

  # After a chain stopped, or a condition that could not be checked: counted, the sentence kept, and
  # past FAILURES_TO_STOP in a row the rule is switched off, saying why.
  # was_ran: a run counted as ran when its delivery was queued, now failed.
  def failed!(message, was_ran: false)
    message = message.to_s.truncate(250)
    self.class.where(id: id).update_all([ "failures_count = failures_count + 1, failures_in_a_row = failures_in_a_row + 1, " \
      "runs_count = runs_count - ?, last_error = ?, last_run_at = ?", was_ran ? 1 : 0, message, Time.current ])
    reload
    return unless enabled? && failures_in_a_row >= FAILURES_TO_STOP

    switch_off!("Switched off: it failed #{FAILURES_TO_STOP} times in a row. The last: #{message}")
  end

  # A webhook run's delivery arrived: the failures in a row start again.
  def delivered! = self.class.where(id: id).update_all(failures_in_a_row: 0, last_error: nil)

  def skipped!(count = 1)
    self.class.where(id: id).update_all([ "skipped_count = skipped_count + ?", count ])
  end

  # Starts the one job that runs this rule's queued runs, oldest first, in
  # batches (RunRulesJob), unless one is queued or running already. So a
  # paste of 5,000 rows queues one job for the rule, not 5,000.
  # Called inside the writer's transaction: the job starts after it commits.
  def drain_later
    ActiveRecord.after_all_transactions_commit { RunRulesJob.perform_later(id, leased: true) if take_lease }
  end

  # Takes the drain lease (one conditional UPDATE). Answers whether it did.
  def take_lease
    self.class.where(id: id).where("drain_queued_at IS NULL OR drain_queued_at < ?", DRAIN_LEASE.ago)
      .update_all(drain_queued_at: Time.current) == 1
  end

  def keep_lease = self.class.where(id: id).update_all(drain_queued_at: Time.current)

  def release_lease = self.class.where(id: id).update_all(drain_queued_at: nil)

  def queued_runs? = runs.where(state: "queued").exists?

  private
    # A condition, or a value to set, that no longer fits its field (a
    # choice deleted, a field retyped).
    def value_problems
      problems = []
      condition.sql if trigger == "changed" && trigger_field
      problems << "#{trigger_field&.name || "Its field"} is no longer a date field." if trigger == "date" && trigger_field && trigger_field.type != "date"
      if action == "set_field" && (field = action_field) && !action_settings["value"].nil?
        field.value_type.cast(action_settings["value"])
      end
      problems
    rescue Field::Type::Invalid => invalid
      problems + [ invalid.message ]
    end
end
