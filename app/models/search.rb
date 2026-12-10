# Search (M13): one object, one public call. Search.new(member).find(text,
# group:, offset:, limit:) answers the pages and rows the member may see
# whose words match, grouped as pages and rows, each group with its total.
#
# What the member may see is decided in the query, before paging, through
# Access: a page or table must be in Access#visible (outside the trash, not
# restricted away from them), a row must be untrashed and its table visible.
# So totals and "more" count only what they may see, and nothing hidden is
# ever counted, named or hinted at. The index holds only a row's own
# text-like fields (Search::Text), which anyone who may view the table may
# see (the M6 rule), and snippets are built from those and the body.
#
# Ranked: title matches first, then by FTS5's bm25 with titles weighted
# above bodies, then by id. Text reaches FTS5 only as quoted words
# (Search::Terms). The API (/api/v1/search) and the MCP search tool are to
# call find too.
class Search
  GROUPS = %w[pages rows].freeze
  PER_GROUP = 10
  MAXIMUM_LIMIT = 50
  MAXIMUM_OFFSET = 10_000
  TITLE_WEIGHT = 10.0

  # A found page: the page, its table for a row, and a snippet ([before,
  # match, after], or nil), with the field it came from for a row. choices:
  # when that field is a select, the row's choices, drawn as chips.
  Item = Data.define(:page, :table, :snippet, :field, :choices)
  # One group: its items in rank order, how many there are in all, and where they start.
  Group = Data.define(:items, :total, :offset) do
    def more? = offset + items.size < total
  end
  Result = Data.define(:text, :pages, :rows) do
    def empty? = pages.total.zero? && rows.total.zero?
    def total = pages.total + rows.total
  end

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  # group: "pages" or "rows" for one group only (paging it); nil for both.
  def find(text, group: nil, offset: 0, limit: PER_GROUP)
    text = "" unless text.is_a?(String)
    terms = Search::Terms.new(text)
    offset = [ whole(offset, 0), 0 ].max
    limit = whole(limit, PER_GROUP).clamp(1, MAXIMUM_LIMIT)
    groups = GROUPS.to_h do |name|
      [ name.to_sym, terms.blank? || (group.present? && group.to_s != name) ? empty : group_for(name, terms, offset, limit) ]
    end
    Result.new(text: text.to_s, **groups)
  end

  private
    def empty = Group.new(items: [], total: 0, offset: 0)

    # A whole number from text or a number; anything else is the default.
    def whole(value, default) = (value.is_a?(String) || value.is_a?(Integer) ? Integer(value.to_s, 10, exception: false) : nil) || default

    def group_for(name, terms, offset, limit)
      scope = matching(name, terms)
      total = fts(default: 0) { scope.count }
      return Group.new(items: [], total: total, offset: offset) if total.zero? || offset >= total || offset > MAXIMUM_OFFSET

      ranked = scope.reorder(Arel.sql(Page.sanitize_sql([ <<~SQL.squish, terms.title_match ])))
        (pages.id IN (SELECT rowid FROM search_index WHERE search_index MATCH ?)) DESC,
        bm25(search_index, #{TITLE_WEIGHT}, 1.0), pages.id
      SQL
      ids = fts(default: []) { ranked.offset(offset).limit(limit).pluck("pages.id") }
      Group.new(items: items(ids, terms), total: total, offset: offset)
    end

    # The pages of a group whose index entry matches, that the member may see.
    def matching(name, terms)
      visible = @access.visible
      found = Page.joins("JOIN search_index ON search_index.rowid = pages.id")
        .where("search_index MATCH ?", terms.match).where(trashed_at: nil)
      if name == "pages"
        found.where.not(kind: "row").where(id: visible.select(:id))
      else
        found.where(kind: "row").where(parent_id: visible.where(kind: "table").select(:id))
      end
    end

    # Search::Terms only ever sends quoted words, so FTS5 should never refuse
    # one; if it does, nothing is found (default) rather than the member seeing an error.
    def fts(default:)
      yield
    rescue ActiveRecord::StatementInvalid => error
      raise unless error.message.include?("fts5")

      Rails.logger.error("Search: FTS5 refused a query: #{error.message}")
      default
    end

    def items(ids, terms)
      pages = Page.where(id: ids).includes(:rich_text_body).index_by(&:id)
      tables = Page.where(id: pages.values.select(&:row?).map(&:parent_id).uniq).includes(:fields).index_by(&:id)
      ids.filter_map do |id|
        page = pages[id] or next
        table = tables[page.parent_id] if page.row?
        field, snippet, choices = snippet_for(page, table, terms)
        Item.new(page: page, table: table, snippet: snippet, field: field&.name, choices: choices)
      end
    end

    # The first of the row's values, then the body, holding a word searched for.
    def snippet_for(page, table, terms)
      if table
        Search::Text.values(page, table.fields.to_a).each do |field, text|
          next unless (snippet = Search::Snippet.around(text, terms))

          return [ field, snippet, (field.value_type.chosen(field.value_type.read(page)) if field.value_type.is_a?(Field::Types::Choices)) ]
        end
      end
      [ nil, Search::Snippet.around(Search::Text.body(page.rich_text_body), terms) ]
    end
end
