require "test_helper"

# Search finds only what the member may see, counts only that, survives any
# text, and its index follows every change.
class SearchTest < ActiveSupport::TestCase
  setup do
    body(pages(:handbook), "<p>Bring a zephyr fan to the site.</p>")
    body(pages(:plans), "<p>The zephyr plan is private.</p>")
    body(pages(:drawings), "<p>Zephyr drawings, under the plans.</p>")
    body(pages(:old_notes), "<p>An old zephyr note, in the trash.</p>")
    @jobs = create_jobs_table
    @note = add_field(@jobs.table, "Note", "long_text")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @note.key => "Check the zephyr vents" })
    @secret = Page.add_table(created_by: members(:owner), title: "Secret jobs")
    Rows::Write.new(members(:owner)).create(@secret, @secret.fields.first.key => "Zephyr bid")
    Sharing.new(members(:owner), pages(:plans)).restrict
    Sharing.new(members(:owner), @secret).restrict
  end

  test "who finds what: restricted pages, shares, the trash and roles, counted only as seen" do
    Sharing.new(members(:owner), pages(:plans)).add(members(:viewer), "view")
    expected = {
      owner: { pages: %w[Drawings Handbook Plans], rows: [ "Roof", "Zephyr bid" ] },
      editor: { pages: %w[Handbook], rows: %w[Roof] },
      viewer: { pages: %w[Drawings Handbook Plans], rows: %w[Roof] },
      former: { pages: [], rows: [] }
    }
    expected.each do |member, wanted|
      result = Search.new(members(member)).find("zephyr")
      assert_equal wanted[:pages], result.pages.items.map { it.page.title }.sort, "#{member}'s pages"
      assert_equal wanted[:rows], result.rows.items.map { it.page.title }.sort, "#{member}'s rows"
      assert_equal wanted[:pages].size, result.pages.total, "#{member}'s page count"
      assert_equal wanted[:rows].size, result.rows.total, "#{member}'s row count"
    end
    assert Search.new(nil).find("zephyr").empty?, "nobody signed in finds nothing"
  end

  test "a snippet comes only from what the member may see, and never from another table, a mention or an embed" do
    shop = create_shop
    mention = %(<action-text-attachment sgid="#{members(:owner).attachable_sgid}" content-type="application/vnd.actiontext.mention"></action-text-attachment>)
    embed = %(<action-text-attachment sgid="#{shop.customers.default_view.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>)
    body(pages(:handbook), "<p>Ask #{mention} about it.</p>#{embed}", session: Session.create!(member: members(:owner), last_active_at: Time.current))
    Sharing.new(members(:owner), shop.customers).restrict

    editor = Search.new(members(:editor))
    [ "Acme", "555 0100", "Olive", "Customers" ].each do |hidden|
      result = editor.find(hidden)
      assert result.empty?, "the editor finds #{hidden}: #{result.pages.items.map { it.page.title }} #{result.rows.items.map { it.page.title }}"
    end
    assert_equal [ "Acme Builders" ], Search.new(members(:owner)).find("acme").rows.items.map { it.page.title }

    item = Search.new(members(:editor)).find("vents").rows.items.first
    assert_equal [ "Roof", "Jobs", "Note" ], [ item.page.title, item.table.title, item.field ]
    assert_equal [ "Check the zephyr ", "vents", "" ], item.snippet
  end

  test "hostile search text is read as words, never as FTS syntax" do
    search = Search.new(members(:owner))
    [ '"', '"zephyr', "zeph*", "*", "NEAR(zephyr fan)", "title:zephyr", "{title body}: zephyr", "zephyr OR bring", "-zephyr", "^zephyr",
      "(", ")", "AND", "NOT", "zephyr AND", "\\", "'; DROP TABLE pages; --", "zephyr\u0000", "zéphyr", "ZEPHYR", "\u{1F600}", "a" * 1_000 ].each do |text|
      assert_kind_of Search::Result, search.find(text), text.inspect
    end
    assert_equal %w[Drawings Handbook Plans], search.find('"zephyr').pages.items.map { it.page.title }.sort, "a stray quote is not a phrase"
    assert_equal [], search.find("NEAR(zephyr fan)").pages.items.map { it.page.title }, "NEAR is a word, which no page holds"
    assert_equal [], search.find("title:zephyr").pages.items.map { it.page.title }, "title is a word that no zephyr page holds"
    assert_equal [], search.find("zephyr OR drawings").pages.items.map { it.page.title }, "OR is a word too, and every word must match"
    assert_equal [ "Handbook" ], search.find("zephyr fan").pages.items.map { it.page.title }
    assert_equal %w[Drawings Handbook Plans], search.find("zéphyr").pages.items.map { it.page.title }.sort, "accents are ignored"
  end

  test "words match as prefixes as the member types, and title matches rank first" do
    Page.add(created_by: members(:owner), title: "Zephyr checklist")
    body(pages(:projects), "<p>zephyr zephyr zephyr zephyr zephyr zephyr</p>")
    result = Search.new(members(:owner)).find("zeph")
    assert_equal "Zephyr checklist", result.pages.items.first.page.title
    assert_equal "Projects", result.pages.items.second.page.title, "then by how well the body matches"
    assert_equal [ "Bring a ", "zephyr", " fan to the site." ], result.pages.items.find { it.page.title == "Handbook" }.snippet
  end

  test "paging counts what the member may see and says when there is more" do
    12.times { |i| Page.add(created_by: members(:owner), title: "Quartz #{i}") }
    first = Search.new(members(:editor)).find("quartz", group: "pages", limit: 5)
    assert_equal [ 12, 5, true ], [ first.pages.total, first.pages.items.size, first.pages.more? ]
    assert_equal 0, first.rows.total, "only the group asked for"
    last = Search.new(members(:editor)).find("quartz", group: "pages", offset: 10, limit: 5)
    assert_equal [ 2, false ], [ last.pages.items.size, last.pages.more? ]
  end

  test "the index follows creating, editing, trashing, restoring and deleting rows for good" do
    write = Rows::Write.new(members(:owner))
    gate = write.create(@jobs.table, @jobs.name.key => "Gate", @note.key => "obsidian hinge").row
    assert_equal %w[Gate], rows_for("obsidian")

    write.update(gate, { @note.key => "basalt hinge" })
    assert_equal [], rows_for("obsidian")
    assert_equal %w[Gate], rows_for("basalt")
    write.update(gate, { @jobs.name.key => "Garden gate" })
    assert_equal [ "Garden gate" ], rows_for("garden")

    write.trash(gate)
    assert_equal [], rows_for("basalt")
    write.restore(Page.find(gate.id))
    assert_equal [ "Garden gate" ], rows_for("basalt")

    Page.find(gate.id).trash
    Page.find(gate.id).destroy_for_good(by: members(:owner))
    assert_equal [], rows_for("basalt")
    assert_equal 0, index_count(gate.id), "its entry is gone"

    write.clear(@jobs.table, [ @jobs.roof.id ], [ @note.key ])
    assert_equal [], rows_for("vents")
  end

  test "the index follows a field deleted, retyped, a choice renamed, a page renamed and a body saved" do
    assert_equal %w[Roof], rows_for("vents")
    shape = Fields::Shape.new(members(:owner), @jobs.table)
    assert_equal %w[Roof], rows_for("open")
    choice = @jobs.status.value_type.choices.first
    assert shape.update_choices(@jobs.status.reload, [ { "id" => choice["id"], "name" => "Waiting" }, @jobs.status.value_type.choices.second ]).ok?
    assert_equal %w[Roof], rows_for("waiting")
    assert_equal [], rows_for("open")

    code = add_field(@jobs.table, "Code", "text")
    Rows::Write.new(members(:owner)).update(Page.find(@jobs.fence.id), { code.key => "77" })
    assert_equal %w[Fence], rows_for("77")
    assert shape.retype(code.reload, type: "number").ok?
    assert_equal [], rows_for("77"), "a number is not searched"

    assert shape.delete(@note.reload).ok?
    assert_equal [], rows_for("vents")

    page = pages(:handbook)
    page.update!(title: "Site rules")
    assert_equal [ "Site rules" ], pages_for("rules")
    assert_equal [], pages_for("handbook")
    body(page.reload, "<p>Gravel only.</p>")
    assert_equal [ "Site rules" ], pages_for("gravel")
    assert_equal [], Search.new(members(:owner)).find("zephyr").pages.items.map(&:page).select { it.id == page.id }

    body(Page.find(@jobs.roof.id), "<p>Pitch is steep.</p>")
    assert_equal %w[Roof], rows_for("steep"), "a row's body is searched too"
  end

  test "a table in the trash takes its rows out of search, and the rebuild repairs the index" do
    Page.find(@jobs.table.id).trash
    assert_equal [], rows_for("vents")
    Page.find(@jobs.table.id).restore
    assert_equal %w[Roof], rows_for("vents")

    Page.connection.execute("INSERT INTO search_index (search_index) VALUES ('delete-all')") # emptied, as damage would
    assert_equal [], rows_for("vents")
    Search::Index.rebuild
    assert_equal %w[Roof], rows_for("vents")
    assert_equal %w[Handbook], pages_for("fan")
  end

  test "a query FTS5 refuses finds nothing, whichever of its two it refuses" do
    Page.add(created_by: members(:owner), title: "Quarterly plan")
    [ 1, 2 ].each do |refused|
      search = Search.new(members(:owner))
      calls = 0
      search.define_singleton_method(:fts) do |**options, &block|
        super(**options) { (calls += 1) == refused ? raise(ActiveRecord::StatementInvalid, "fts5: syntax error") : block.call }
      end
      assert_empty search.find("quarterly", group: "pages").pages.items, "query #{refused}"
      assert_equal refused, calls
    end
  end

  private
    def body(page, html, session: nil)
      page = Page.find(page.id)
      assert page.update_body(html, version: page.body_version, session: session), page.errors.full_messages.to_sentence
    end

    def rows_for(text) = Search.new(members(:owner)).find(text).rows.items.map { it.page.title }
    def pages_for(text) = Search.new(members(:owner)).find(text).pages.items.map { it.page.title }
    def index_count(id) = Page.connection.select_value("SELECT count(*) FROM search_index WHERE rowid = #{id.to_i}")
end
