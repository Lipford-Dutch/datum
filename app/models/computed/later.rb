# Work a paste's rows reach on other tables, collected while the rows are
# written and done once at the end (Rows::Write#deferring_linked): rows of a
# table and the keys to work out there.
class Computed::Later
  include Enumerable

  def initialize
    @work = Hash.new { |hash, key| hash[key] = Set.new }
  end

  def add(table, ids, keys)
    @work[[ table, keys.sort ]].merge(Array(ids))
  end

  # Yields table, keys and ids, a table's keys at a time.
  def each
    @work.each { |(table, keys), ids| yield table, keys, ids.to_a }
  end
end
