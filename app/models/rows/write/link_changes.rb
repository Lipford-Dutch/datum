# Part of Rows::Write: one write changes at most LINK_CHANGES links in a
# cell (added or removed), so a list of 10,000 rows never holds the database
# for long. The rest go to a BulkTask of kind "link" (Rows::LinkChanges),
# which makes them through the write path in chunks, after commit, with
# progress on the table's stream. Removals go first, then additions in the
# order given.
module Rows::Write::LinkChanges
  LIMIT = 500

  # changed: { key => new stored value }. Answers [changed with each large
  # link change cut to LIMIT, { key => [[op, id]] } for the rest].
  def self.split(fields, changed, current)
    rest = {}
    links = fields.select(&:link?).index_by(&:key)
    trimmed = changed.to_h do |key, value|
      next [ key, value ] unless links.key?(key)

      old = Array(current[key])
      new = Array(value)
      ops = (old - new).map { [ "remove", it ] } + (new - old).map { [ "add", it ] }
      next [ key, value ] if ops.size <= LIMIT

      now, later = ops.first(LIMIT), ops.drop(LIMIT)
      rest[key] = later
      removed = now.select { it.first == "remove" }.map(&:last)
      added = now.select { it.first == "add" }.map(&:last)
      [ key, (old - removed + added).presence ]
    end
    [ trimmed, rest ]
  end
end
