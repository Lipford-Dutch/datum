# A page's activity: its comments and its change log merged in time order,
# a batch at a time. Everything, newest first; or the comments only, oldest
# first, as a thread reads. Paging is by a cursor (the time, kind and id of
# the last entry shown), so a batch costs the same at the 50th as at the
# 5,000th change: two queries over (page_id, created_at), whatever the log
# holds. The caller has asked Access whether the member may view the page.
class Activity
  PER_BATCH = 50
  FILTERS = %w[all comments].freeze

  # rank orders a change and a comment made at the same moment.
  Entry = Data.define(:at, :rank, :id, :record) do
    def comment? = record.is_a?(Comment)
    def key = [ at, rank, id ]
  end

  CURSOR = /\A(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z)_([01])_(\d+)\z/

  attr_reader :page, :filter

  def initialize(page, filter: nil, cursor: nil)
    @page = page
    @filter = filter.to_s.in?(FILTERS) ? filter.to_s : "all"
    @cursor = parse(cursor)
  end

  def comments_only? = filter == "comments"

  # The entries of this batch, in the order shown.
  def entries = loaded.first(PER_BATCH)

  # The cursor for the next batch, or nil when this is the last.
  def next_cursor
    return unless loaded.size > PER_BATCH

    last = entries.last
    "#{last.at.utc.iso8601(6)}_#{last.rank}_#{last.id}"
  end

  # The sentences for this batch's changes (Activity::Sentences).
  def sentences = @sentences ||= Activity::Sentences.new(page, entries.reject(&:comment?).map(&:record))

  private
    def loaded
      @loaded ||= begin
        found = comments + changes
        found = found.sort_by(&:key)
        (comments_only? ? found : found.reverse).first(PER_BATCH + 1)
      end
    end

    def comments
      scope = Comment.where(page_id: page.id).includes(:member, :rich_text_body)
      scope = comments_only? ? scope.order(:created_at, :id) : scope.order(created_at: :desc, id: :desc)
      entries_from(after(scope, 1), 1)
    end

    # Only rows and tables keep a change log. An import's changes (M13) show
    # as one entry, its first, which reads as the import (Activity::Sentences).
    def changes
      return [] if comments_only? || page.page?

      firsts = Change.where(page_id: page.id).where.not(import_id: nil).group(:import_id).select("MIN(changes.id)")
      scope = Change.where(page_id: page.id).where(import_id: nil).or(Change.where(id: firsts))
        .includes(:member, :form, :rule).order(created_at: :desc, id: :desc)
      entries_from(after(scope, 0), 0)
    end

    def entries_from(scope, rank)
      scope.limit(PER_BATCH + 1).map { Entry.new(at: it.created_at, rank: rank, id: it.id, record: it) }
    end

    # The part of scope after the cursor, for a source whose entries have rank.
    def after(scope, rank)
      return scope unless @cursor

      at, cursor_rank, id = @cursor
      table = scope.klass.quoted_table_name
      if comments_only?
        scope.where("#{table}.created_at > :at OR (#{table}.created_at = :at AND #{table}.id > :id)", at: at, id: id)
      elsif rank < cursor_rank
        scope.where("#{table}.created_at <= ?", at)
      elsif rank > cursor_rank
        scope.where("#{table}.created_at < ?", at)
      else
        scope.where("#{table}.created_at < :at OR (#{table}.created_at = :at AND #{table}.id < :id)", at: at, id: id)
      end
    end

    def parse(cursor)
      parts = cursor.to_s.match(CURSOR) or return
      [ Time.iso8601(parts[1]), parts[2].to_i, parts[3].to_i ]
    rescue ArgumentError
      nil
    end
end
