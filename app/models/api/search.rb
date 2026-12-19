# Search through the API and MCP (M13): Search#find, the one search, for the
# agent as a member, so what it finds and counts is what Access lets it see.
# One list, in the API's list shape: the pages (and tables) found, then the
# rows, paged across both; group ("pages" or "rows") pages one of them. Each
# item names its page (and a row its table) and a snippet of plain text
# around the first word found.
class Api::Search < Api::Base
  GROUPS = Search::GROUPS

  def call(params)
    params = input(params).only!(%w[q group offset limit])
    text = params.string("q", required: true, maximum: 500)
    group = params.string("group")
    refuse!([ { "message" => "group is pages or rows.", "field" => "group" } ]) if group && !group.in?(GROUPS)
    paging = Api::Paging.new(params, maximum: Search::MAXIMUM_LIMIT)

    items, total = group ? one(text, group, paging) : both(text, paging)
    paging.list(items.map { item(it) }, total)
  end

  private
    def search = @search ||= Search.new(member)

    def one(text, group, paging)
      found = search.find(text, group: group, offset: paging.offset, limit: paging.limit).public_send(group)
      [ found.items, found.total ]
    end

    # Pages first, then rows: the page of the list that offset and limit name.
    def both(text, paging)
      pages = search.find(text, group: "pages", offset: paging.offset, limit: paging.limit).pages
      room = paging.limit - pages.items.size
      rows_offset = [ paging.offset - pages.total, 0 ].max
      rows = search.find(text, group: "rows", offset: rows_offset, limit: [ room, 1 ].max).rows
      [ pages.items + (room.positive? ? rows.items : []), pages.total + rows.total ]
    end

    def item(found)
      page = found.page
      table = found.table && { "id" => found.table.id, "title" => found.table.title, "url" => json.page_url(found.table) }.compact
      data = {
        "kind" => page.kind, "id" => page.id, "title" => page.title,
        "table" => table,
        "field" => found.field, "snippet" => found.snippet&.join
      }
      if (url = json.page_url(page))
        data["url"] = url
      end
      data
    end
end
