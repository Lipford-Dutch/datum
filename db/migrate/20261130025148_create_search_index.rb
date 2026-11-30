# M13: search. A contentless FTS5 index (it keeps no copy of the text) with
# one entry per page, keyed by the page's id: the title, and the body text
# (for a row, its text-like field values and its body). Kept current by the
# write path and the body save; snippets are built from the page itself.
class CreateSearchIndex < ActiveRecord::Migration[8.1]
  def change
    create_virtual_table :search_index, :fts5,
      [ "title", "body", "content=''", "contentless_delete=1", "tokenize='unicode61 remove_diacritics 2'", "prefix='2 3'" ]
  end
end
