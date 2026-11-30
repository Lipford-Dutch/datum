# Search through the API and MCP. M13 builds search (SQLite FTS5); until it
# lands this answers 501 with a sentence.
class Api::Search < Api::Base
  def call(params)
    params = input(params).only!(%w[q offset limit])
    params.string("q", required: true, maximum: 500)
    # M13: fill in here. Search what the member may see (Access), page titles,
    # bodies and row values, and answer Api::Paging's list shape.
    raise Api::Error.new(501, "Search is not available yet. It arrives with import and export (M13).")
  end
end
