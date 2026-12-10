class Current < ActiveSupport::CurrentAttributes
  attribute :session
  attribute :time_zone # Clock.zone's, kept for the request or job
  delegate :member, to: :session, allow_nil: true
end
