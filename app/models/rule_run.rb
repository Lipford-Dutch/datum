# One time a rule was set off (M12), and what came of it: queued, running,
# then ran, skipped or failed, with a sentence. depth counts the rules'
# writes that led to it (a member's write sets off depth 1), so a chain of
# rules setting each other off stops past Rule::MAX_DEPTH. A run that sent
# a webhook names its delivery, whose tries the rule screen shows.
class RuleRun < ApplicationRecord
  STATES = %w[queued running ran skipped failed].freeze
  STUCK_AFTER = 5.minutes # a run still "running" this long ended with its process
  KEEP_FOR = 30.days
  SHOWN = 50

  belongs_to :rule
  belongs_to :row, class_name: "Page", optional: true
  belongs_to :delivery, optional: true

  validates :state, inclusion: { in: STATES }

  scope :finished, -> { where(state: %w[ran skipped failed]) }

  # Takes up to limit of rule's queued runs, oldest first, for this job: one
  # conditional UPDATE marks them with the job's own claim, so two jobs never
  # run one run twice. Answers the runs claimed.
  def self.claim(rule, limit)
    token = SecureRandom.hex(8)
    ids = where(rule_id: rule.id, state: "queued").order(:id).limit(limit).pluck(:id)
    return [] if ids.empty?

    where(id: ids, state: "queued").update_all(state: "running", claim_token: token, updated_at: Time.current)
    where(id: ids, claim_token: token).order(:id).to_a
  end

  # Records what came of it, if this try still holds it (a run the sweep took
  # back and gave to another job is that job's to finish).
  def finish(state, message)
    scope = self.class.where(id: id)
    scope = scope.where(claim_token: claim_token) if claim_token
    scope.update_all(state: state, message: message.to_s.truncate(250), claim_token: nil, delivery_id: delivery_id, updated_at: Time.current) == 1
  end
end
