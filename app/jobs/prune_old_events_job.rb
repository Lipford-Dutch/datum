# Prunes pull-feed events older than Event::RETENTION (30 days).
class PruneOldEventsJob < ApplicationJob
  def perform
    Event.prune!
  end
end
