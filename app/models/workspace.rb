# The workspace's own settings, kept in one row (an install holds one
# workspace). Only owners change them (WorkspacesController). week_start is
# the day a calendar's weeks begin on: 0 Sunday (the default) to 6 Saturday.
#
# M15: time_zone is the zone TODAY(), NOW() and the daily recalculation use
# (Datum.time_zone) and every time is read and written in (Clock), an IANA name. A new workspace starts with
# DATUM_TIME_ZONE, or UTC; a row from before M15 reads that until an owner
# saves a zone. Changing it works out again, through a BulkTask per table,
# every formula that reads the time. demo: what the sample workspace made
# (Demo), by kind: the ids of its pages, tables, rows, fields, views and rules.
class Workspace < ApplicationRecord
  DAYS = %w[Sunday Monday Tuesday Wednesday Thursday Friday Saturday].freeze

  attribute :demo, :json, default: -> { {} }

  validates :week_start, inclusion: { in: 0..6, message: "must be a day of the week" }
  validates :instance_id, presence: true
  validate :time_zone_known

  before_validation(on: :create) { self.instance_id ||= SecureRandom.uuid }
  before_create { self.feed_generation ||= SecureRandom.hex(16) } # changed by a restore (Datum::Restore)
  before_create { self.time_zone ||= Datum.default_time_zone.tzinfo.name }

  after_save { Current.time_zone = nil }

  # The one row, made on first use.
  def self.current = first || create!

  # The saved zone, or nil when there is no workspace row or none saved.
  def self.time_zone
    name = pick(:time_zone)
    ActiveSupport::TimeZone[name] if name.present?
  end

  # The zones an owner can pick: one per IANA name, labelled as Rails names
  # them ("(GMT-05:00) Eastern Time (US & Canada)"), plus the saved one when
  # it is not among them.
  def self.zone_choices(current)
    choices = ActiveSupport::TimeZone.all.uniq { it.tzinfo.name }.map { [ it.to_s, it.tzinfo.name ] }
    choices.any? { it.last == current } ? choices : choices + [ [ current, current ] ]
  end

  def zone = ActiveSupport::TimeZone[zone_name]

  def zone_name = time_zone.presence || Datum.default_time_zone.tzinfo.name

  # The workspace's date now.
  def today = Time.current.in_time_zone(zone).to_date

  # Saves a new zone and, when it changed, starts a recalculation of each
  # table's time-reading formulas as member. Answers whether it saved.
  def change_time_zone(name, by:)
    before = zone_name
    return false unless update(time_zone: name.to_s.strip)

    Computed::TimeReading.recalculate_all(by: by) unless zone_name == before
    true
  end

  private
    def time_zone_known
      return if time_zone.nil? || ActiveSupport::TimeZone[time_zone]

      errors.add(:time_zone, "must be a time zone from the list")
    end
end
