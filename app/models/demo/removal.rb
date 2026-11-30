# Removing the sample workspace (Demo): what it made goes, for good, and
# nothing a member added does unless they say so. Before anything is
# deleted, plan finds what members added that depends on the sample, so the
# confirmation can name it:
#   - pages under the sample's pages are moved to the top level, kept;
#   - rows added to its tables go with them only if the owner ticks that
#     (rows: true); otherwise nothing is removed;
#   - link fields on other tables that point into the sample are deleted,
#     with their values and their partners, only if the owner ticks that
#     (links: true), and the lookups and rollups reading through them are
#     named, as they will show an error;
#   - fields, views and rules a member added to the sample's tables go with
#     the tables, and pages that embed one of its views will say the view is
#     gone: both are named.
# The removal runs in one transaction, as the owner, through Page::Tree
# (moving), Fields::Shape (the links) and Page::Trash (deleting for good).
class Demo::Removal
  Named = Data.define(:id, :name)
  Plan = Data.define(:pages, :tables, :row_count, :moving, :added_rows, :links, :readers, :with_tables, :embeds) do
    def asks_rows? = added_rows.any?
    def asks_links? = links.any?
  end
  Result = Data.define(:problems) do
    def ok? = problems.empty?
  end

  ROWS_SHOWN = 10 # names of added rows listed; the rest are counted

  attr_reader :owner

  def initialize(owner)
    raise Demo::Refused, "Only an owner can add or remove the sample workspace." unless owner&.owner?

    @owner = owner
  end

  def plan
    tables = Page.where(id: Demo.ids("tables"), kind: "table").to_a
    table_ids = tables.map(&:id)
    pages = Page.where(id: Demo.ids("pages")).where.not(id: table_ids).to_a
    links = outside_links(table_ids)
    Plan.new(
      pages: pages.map { named(it) }, tables: tables.map { named(it) },
      row_count: Page.rows.where(parent_id: table_ids, id: Demo.ids("rows")).count,
      moving: Page.where(parent_id: pages.map(&:id)).where.not(id: Demo.ids("pages")).not_rows.ordered.map { named(it) },
      added_rows: added_rows(tables),
      links: links.map { Named.new(id: it.id, name: "#{it.name} in #{it.table.name}") },
      readers: readers_of(links).map { Named.new(id: it.id, name: "#{it.name} in #{it.table.name}") },
      with_tables: with_tables(table_ids),
      embeds: embedding_pages(table_ids, pages).map { named(it) })
  end

  # rows, links: the owner ticked deleting the rows members added to the
  # sample's tables, and the links into it from other tables.
  def remove(rows: false, links: false)
    Page.transaction do
      Page.uncached do
        plan = self.plan
        problems = []
        problems << "Tick deleting the #{count(plan.added_rows.sum { it[:count] }, "row")} added to the sample's tables, or the sample stays." if plan.asks_rows? && !rows
        problems << "Tick removing the #{count(plan.links.size, "link field")} on your own tables that point into the sample, or the sample stays." if plan.asks_links? && !links
        next Result.new(problems: problems) if problems.any?

        move_out(plan.moving)
        delete_links(plan.links)
        Page.where(id: Demo.ids("pages")).find_each { Page.find_by(id: it.id)&.destroy_for_good(by: owner) }
        Workspace.current.update!(demo: {})
        Result.new(problems: [])
      end
    end
  end

  private
    def named(page) = Named.new(id: page.id, name: page.name)

    def count(number, word) = "#{number} #{number == 1 ? word : word.pluralize}"

    # { table:, count:, names: } for each sample table with rows the sample did not make.
    def added_rows(tables)
      tables.filter_map do |table|
        scope = table.live_rows.where.not(id: Demo.ids("rows"))
        total = scope.count
        { table: table.name, count: total, names: scope.ordered.limit(ROWS_SHOWN).map(&:name) } if total.positive?
      end
    end

    # Link fields on tables the sample did not make whose rows link into its tables.
    def outside_links(table_ids)
      Field.where(type: "link").where.not(table_id: table_ids).includes(:table)
        .select { it.options["table"].to_i.in?(table_ids) && it.table&.table? }
    end

    # Lookups and rollups on other tables that read through those links.
    def readers_of(links)
      return [] if links.empty?

      keys = links.group_by(&:table_id).transform_values { it.map(&:key) }
      Field.where(type: %w[lookup rollup], table_id: keys.keys).includes(:table).select { keys[it.table_id].include?(it.options["link"]) }
    end

    # What members added to the sample's tables, which goes with them: "the field Notes on Jobs".
    def with_tables(table_ids)
      fields = Field.where(table_id: table_ids).where.not(id: Demo.ids("fields")).includes(:table)
      views = View.where(table_id: table_ids).where.not(id: Demo.ids("views")).includes(:table)
      rules = Rule.where(table_id: table_ids).where.not(id: Demo.ids("rules")).includes(:table)
      fields.map { "the field #{it.name} on #{it.table.name}" } + views.map { "the view #{it.name} on #{it.table.name}" } +
        rules.map { "the rule #{it.name.presence || it.sentence} on #{it.table.name}" }
    end

    # Pages outside the sample whose body shows a view of one of its tables.
    def embedding_pages(table_ids, pages)
      view_ids = View.where(table_id: table_ids).pluck(:id).to_set
      inside = pages.map(&:id) + table_ids
      ActionText::RichText.where(record_type: "Page", name: "body").where("body LIKE ?", "%#{Embeds::CONTENT_TYPE}%")
        .where.not(record_id: inside).includes(:record).filter_map do |text|
          page = text.record
          page if page && !page.row? && text.body.attachables.any? { it.is_a?(View) && view_ids.include?(it.id) }
        end
    end

    # Members' pages under the sample's pages, kept: moved to the top level,
    # with whatever restriction they had there.
    def move_out(moving)
      Page.where(id: moving.map(&:id)).ordered.each do |page|
        Sharing.keep_restriction(page)
        page.move_to(parent: nil, sharing_confirmed: true, by: owner)
      end
    end

    # The links into the sample from members' tables, through Fields::Shape
    # (logged, partners and views kept right).
    def delete_links(links)
      Field.where(id: links.map(&:id)).includes(:table).each do |field|
        result = Fields::Shape.new(owner, field.table).delete(field)
        raise Demo::Refused, result.problems.to_sentence unless result.ok?
      end
    end
end
