# Part of Rows::Write: the links table follows a row's link values, inside
# the write's transaction. The row's lines for the field are written again in
# the order of its value; the partner field's lines on the other side gain or
# lose this row; and each row on the other side whose list changed has its
# value set from its lines (vals mirror the lines) and logged, since a link
# is an edit of both rows. When the partner takes one row only, a row on the
# other side linked here leaves the row it was linked to, which loses it too.
#
# Read from the database inside the transaction, never from a list read
# earlier, so two members linking at once both keep their link. Set-based:
# a few statements however many rows a list names, so one large list does
# not hold the database for long (Rows::Write also caps the changes one
# write makes, LINK_CHANGES).
class Rows::Write::Links
  ACTIVITY_SIGNALS = 50
  # log: nil when datum itself does it (rows deleted for good), unlogged.
  def initialize(log:, recalc:)
    @log = log
    @recalc = recalc
    @mirrors = Hash.new { |hash, field| hash[field] = Set.new }
  end

  # row's field now holds ids (its vals are already written).
  def sync(row, field, ids)
    ids = Array(ids)
    old = lines(field, row.id)
    return if old == ids

    Link.where(field_id: field.id, from_id: row.id).delete_all
    insert(field, row.id, ids)
    partner = field.value_type.partner
    return unless partner

    removed = old - ids
    added = ids - old
    Link.where(field_id: partner.id, from_id: removed, to_id: row.id).delete_all if removed.any?
    left = link_back(partner, field, added, row.id)
    @mirrors[partner].merge(removed + added)
    @mirrors[field].merge(left - [ row.id ])
  end

  # New rows' links ({ row id => ids } for field), in a few statements for
  # all of them: their own lines, and the lines back from each row they link
  # to, appended in the order given. A partner that takes one row only moves
  # each linked row, one at a time (sync).
  def created(field, lists)
    lists = lists.reject { |_, ids| Array(ids).empty? }
    return if lists.empty?

    partner = field.value_type.partner
    unless partner.nil? || partner.value_type.many?
      return lists.each { |id, ids| sync(Page.new(id: id), field, ids) }
    end

    now = Time.current
    Link.insert_all(lists.flat_map { |id, ids| Array(ids).each_with_index.map { |to, index| { field_id: field.id, from_id: id, to_id: to, position: index, created_at: now } } })
    return unless partner

    back = lists.flat_map { |id, ids| Array(ids).map { [ it, id ] } }.group_by(&:first)
    last = Link.where(field_id: partner.id, from_id: back.keys).group(:from_id).maximum(:position)
    Link.insert_all(back.flat_map do |other, pairs|
      start = last.fetch(other, -1) + 1
      pairs.each_with_index.map { |(_, id), index| { field_id: partner.id, from_id: other, to_id: id, position: start + index, created_at: now } }
    end)
    @mirrors[partner].merge(back.keys)
  end

  # Sets the lists of the rows on the other side from their lines, once for
  # every write in a batch (a paste of 200 rows linked to one customer
  # writes that customer's list once).
  def flush
    @mirrors.each { |field, ids| mirror(field, ids.to_a) }
    @mirrors.clear
  end

  # Rows deleted for good: before they go, the rows linked to them; after
  # (their lines go with them), those rows' lists are set from their lines.
  def deleting(ids)
    linked = Link.where(to_id: ids).where.not(from_id: ids).distinct.pluck(:field_id, :from_id)
    yield
    linked.group_by(&:first).each do |field_id, pairs|
      field = Field.find_by(id: field_id)
      @mirrors[field].merge(pairs.map(&:last)) if field
    end
  end

  private
    def lines(field, id) = Link.where(field_id: field.id, from_id: id).order(:position, :id).pluck(:to_id)

    def insert(field, row_id, ids)
      return if ids.empty?

      now = Time.current
      Link.insert_all(ids.each_with_index.map { |to, index| { field_id: field.id, from_id: row_id, to_id: to, position: index, created_at: now } })
    end

    # The others' partner lines gain row (at the end of each list), in a few
    # statements for all of them. When the partner holds one row only, each
    # other's earlier row is let go of (its line back goes too, since every
    # line has its line back): answers those rows.
    def link_back(partner, field, others, row_id)
      return [] if others.empty?

      left = []
      unless partner.value_type.many?
        earlier = Link.where(field_id: partner.id, from_id: others).where.not(to_id: row_id)
        left = earlier.distinct.pluck(:to_id)
        if left.any?
          earlier.delete_all
          Link.where(field_id: field.id, from_id: left, to_id: others).delete_all
        end
      end
      missing = others - Link.where(field_id: partner.id, from_id: others, to_id: row_id).pluck(:from_id)
      if missing.any?
        last = Link.where(field_id: partner.id, from_id: missing).group(:from_id).maximum(:position)
        now = Time.current
        Link.insert_all(missing.map { { field_id: partner.id, from_id: it, to_id: row_id, position: last.fetch(it, -1) + 1, created_at: now } })
      end
      left
    end

    # Sets each row's value of field from its lines (one statement per
    # batch, each row taking its own list from a map), logs the changes, and
    # queues what depends on them.
    def mirror(field, ids)
      ids = ids.uniq
      return if ids.empty?

      lists = Link.where(field_id: field.id, from_id: ids).order(:position, :id).pluck(:from_id, :to_id)
        .group_by(&:first).transform_values { it.map(&:last) }
      olds = Page.rows.where(id: ids).pluck(:id, :vals).to_h { |id, vals| [ id, vals.present? ? JSON.parse(vals)[field.key] : nil ] }
      news = olds.to_h { |id, _| [ id, lists[id].presence ] }.reject { |id, new| olds[id] == new }
      return if news.empty?

      now = Time.current
      news.each_slice(500) do |slice|
        map = JSON.generate(slice.to_h { |id, new| [ id.to_s, { field.key => new } ] })
        Page.where(id: slice.map(&:first)).update_all([ <<~SQL.squish, map, now ])
          vals = json_patch(coalesce(vals, '{}'), ? -> ('$."' || pages.id || '"')), updated_at = ?
        SQL
      end
      logged(news, olds, field.key)
      @recalc.touched(field.table, news.keys)
      @recalc.add(field.table, news.keys, [ field.key ])
    end

    # A link is an edit of the rows on both sides: logged, and their
    # activity panels told (a few at most; more reload when opened).
    def logged(news, olds, key)
      return unless @log

      @log.field_values(key, news, old: olds)
      Page.where(id: news.keys.first(ACTIVITY_SIGNALS)).find_each { Activity::Signal.new(it).send_after_commit }
    end
end
