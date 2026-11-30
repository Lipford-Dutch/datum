# Each table's Computed::Plan, kept while one writer works (a paste of 500
# rows is 500 transactions) instead of being built again for every row. A
# kept plan is used only while its table's fields are as they were: their
# count, newest id and latest change, read in one small query each time, so
# a field another member adds, changes or deletes meanwhile is seen at once.
class Computed::Plans
  def initialize
    @kept = {}
  end

  def for(table)
    version = Field.where(table_id: table.id).pick(Arel.sql("COUNT(*)"), Arel.sql("MAX(id)"), Arel.sql("MAX(updated_at)"))
    kept = @kept[table.id]
    return kept.last if kept && kept.first == version

    plan = Computed::Plan.new(table, Field.where(table_id: table.id).ordered.to_a)
    @kept[table.id] = [ version, plan ]
    plan
  end
end
