# When a table is deleted for good, the link fields on other tables that
# link to it go too (its own fields go with it): each one's values are
# removed and logged by the member deleting (unlogged when the 30-day purge
# does it), the field's deletion is logged on its table, and whatever read
# it (lookups and rollups through it, formulas reading it) shows "The table
# Customer linked to was deleted." until it is changed. The trash says so before the
# member confirms (links_to). Called by Page::Trash inside its transaction.
class Fields::Unlink
  # The link fields on other tables that link to table.
  def self.links_to(table)
    Field.where(type: "link").where.not(table_id: table.id).select { it.options["table"] == table.id }
  end

  def initialize(table, by:)
    @table = table
    @by = by
  end

  def call
    breaks = {}
    touched = [ @table.id ]
    tables = self.class.links_to(@table).flat_map do |link|
      other = link.table
      touched << other.id
      # Stored in every row and read by members who never saw the table, so
      # it names the link field, never the table.
      sentence = "The table #{link.name} linked to was deleted."
      broken = Computed::Readers.break(link, ->(_) { sentence })
      Rows::Write.new(@by).remove_field(other, link, check: false)
      Change.create!(page: other, field_key: link.key, old_value: link.definition, new_value: nil, member: @by) if @by
      link.destroy!
      breaks.merge!(other.fit_views!(names: { link.key => link.name })) { |_, a, b| a + b }
      signal(other)
      broken
    end
    tables.compact.uniq(&:id).each { Rows::Write.new(@by).recalculate_table(it.reload, :all) }
    # #103: view links this changed are switched off, saying why.
    Sharing.check_view_links(@by, breaks: breaks, tables: touched + tables.compact.map(&:id))
  end

  private
    def signal(table)
      by = @by&.id
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(Rows::Write.stream(table), { event: :fields, row: nil, changed: {}, by: by }) }
    end
end
