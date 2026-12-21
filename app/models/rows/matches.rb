# Find in a view (#101): the cells whose shown text holds a term. Find is a
# find, not a filter: the view's rows stay as they are, and this answers
# where the matches are among them, for the member as they read the view
# (its filters, sorts and grouping, their private ones included). Each match
# is { place:, row:, field: }: the row's place in the view's order (as the
# grid counts rows), its id and the field's key, in reading order: by place,
# then by field in the order given (the columns on screen, left to right).
# At most LIMIT; more says there were others.
#
# Only the fields given are searched, and of those only the ones the member
# may see (Computed::Sources), so a hidden field or a value from a table they
# may not view never matches. A cell matches on what it shows
# (Rows::Matches::Texts): numbers as shown and as plain digits, dates as the
# grid shows them and as ISO text, choices, people, files and linked rows by
# name; a checkbox is not searched. Case and accents are ignored, as the
# page search ignores them.
class Rows::Matches
  LIMIT = 1_000
  MAXIMUM_TERM = 200
  BATCH = 500

  Result = Data.define(:total, :more, :matches)

  # fields: the keys of the fields searched, in the order they show.
  def initialize(table, member:, term:, fields:, filters: [], sorts: [], group_by: nil)
    @table = table
    @member = member
    @access = Access.new(member)
    @term = Texts.fold(term.to_s.strip.first(MAXIMUM_TERM))
    @keys = Array(fields).map(&:to_s)
    @query = Rows::Query.new(table, member: member, access: @access, filters: filters, sorts: sorts, group_by: group_by)
  end

  # Raises Access::Denied or Rows::Query::Invalid as Rows::Query does.
  def result
    found = search
    Result.new(total: [ found.size, LIMIT ].min, more: found.size > LIMIT, matches: found.first(LIMIT))
  end

  private
    # The view's rows with a mark for each field's condition; the cells
    # marked by a first pass are checked against what they show, a block of
    # rows at a time.
    def search
      texts = Texts.new(@table, searched, @term, @access)
      conditions = Conditions.new(texts, @term).list
      # Asked even for nothing, so a member who may not see the table is refused.
      return @query.ordered_pluck("0").then { [] } if @term.empty? || conditions.empty?

      Conditions.define(Page.connection)
      marked = @query.ordered_pluck(*conditions.map(&:sql)).each_with_index.filter_map do |(id, *marks), place|
        hits = conditions.each_index.select { marks[it] == 1 }
        [ place, id, hits ] if hits.any?
      end
      found = []
      marked.each_slice(BATCH) do |block|
        rows = rows_of(block, conditions)
        texts.block(rows.values) if rows.any?
        block.each do |place, id, hits|
          hits.each do |k|
            condition = conditions[k]
            next unless condition.exact || texts.match?(condition.field, rows.fetch(id))

            found << { place: place, row: id, field: condition.field.key }
            return found if found.size > LIMIT
          end
        end
      end
      found
    end

    # The rows of a block that have a cell to check.
    def rows_of(block, conditions)
      ids = block.filter_map { |_, id, hits| id if hits.any? { !conditions[it].exact } }
      return {} if ids.empty?

      Page.where(id: ids).select(:id, :kind, :parent_id, :vals, :created_at, :updated_at).index_by(&:id)
    end

    # The fields given that this member may see, in the order given.
    def searched
      sources = Computed::Sources.new(@access)
      by_key = @table.fields.index_by(&:key)
      @keys.uniq.filter_map { by_key[it] }.select { sources.allowed?(it) && Texts.searched?(it) }
    end
end
