# The workspace's own settings, kept in one row (an install holds one
# workspace). Only owners change them (WorkspacesController). week_start is
# the day a calendar's weeks begin on: 0 Sunday (the default) to 6 Saturday.
class Workspace < ApplicationRecord
  DAYS = %w[Sunday Monday Tuesday Wednesday Thursday Friday Saturday].freeze

  validates :week_start, inclusion: { in: 0..6, message: "must be a day of the week" }

  # The one row, made on first use.
  def self.current = first || create!
end
