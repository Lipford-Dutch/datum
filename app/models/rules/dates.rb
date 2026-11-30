# Checks a "date arrives" rule (M12): the rows whose date, moved by the
# rule's offset in days, falls between the rule's watch_from day and today,
# in the workspace's time zone (Datum.time_zone). Each fires once per date
# value: what fired is remembered as one RuleDate per rule, row and value,
# written in the same transaction as the runs it queues, so a date fires
# once however often the check runs, never again if the row's date goes
# back to it, and again when the date changes to a new value that arrives
# later.
#
# After each check watch_from moves up to the start of today, so the next
# check looks at today onward: a date set to a day already gone does not
# fire, a day missed while datum was down is still checked, a rule made
# or switched on does not fire for every past date at once (one made today
# fires only for dates from today on), and dates that pass while the table
# is in the trash are not fired when it is restored.
class Rules::Dates
  BATCH = 1_000

  def initialize(rule, now: Time.current)
    @rule = rule
    @now = now
  end

  # Answers how many runs it queued.
  def check
    field = @rule.trigger_field
    return 0 unless @rule.enabled? && field&.type == "date"

    zone = Datum.time_zone
    today = @now.in_time_zone(zone).to_date
    # A table in the trash fires nothing, and its dates that pass meanwhile are not fired once it is restored.
    queued = @rule.table.in_trash? ? 0 : candidates(field, today, zone).each_slice(BATCH).sum { queue(it) }
    Rule.where(id: @rule.id).update_all(watch_from: today.in_time_zone(zone)) if (@rule.watch_from || @rule.created_at) < today.in_time_zone(zone)
    queued
  end

  private
    # [[row id, stored date]] whose day has come since watch_from.
    def candidates(field, today, zone)
      offset = @rule.trigger_settings["offset"].to_i
      latest = today - offset
      earliest = (@rule.watch_from || @rule.created_at).in_time_zone(zone).to_date - offset
      return [] if earliest > latest

      # A day either side as text, so a time stored in UTC is in; then each by its day in the zone.
      type = field.value_type
      scope = @rule.table.live_rows.where(*type.filter_sql(">=", (earliest - 1).iso8601)).where(*type.filter_sql("<", (latest + 2).iso8601))
      scope.select(:id, :vals).find_each(batch_size: BATCH).filter_map do |row|
        value = row.values[field.key]
        [ row.id, value ] if value && (earliest..latest).cover?(day(value, zone))
      end
    end

    # Queues the runs for the rows not fired for yet, and remembers them, in one transaction.
    def queue(due)
      Rule.transaction do
        Rule.uncached do
          fired = RuleDate.where(rule_id: @rule.id, row_id: due.map(&:first)).pluck(:row_id, :value).to_set
          fresh = due.reject { fired.include?(it) }
          next 0 if fresh.empty?

          now = Time.current
          RuleDate.insert_all(fresh.map { |id, value| { rule_id: @rule.id, row_id: id, value: value, created_at: now } }, unique_by: %i[rule_id row_id value])
          Rules::Queue.new(@rule).add(fresh.map(&:first), depth: 1)
        end
      end
    end

    # The day a stored date falls on in the workspace's time zone.
    def day(value, zone)
      value.to_s.length > 10 ? Time.iso8601(value).in_time_zone(zone).to_date : Date.iso8601(value)
    end
end
