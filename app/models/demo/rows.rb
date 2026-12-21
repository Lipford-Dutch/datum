# The sample workspace's rows (Demo::Sample), added through Rows::Write as
# a paste or an import adds them, a table at a time, so the links' other
# sides and every lookup, rollup and formula are worked out as they go. As
# a bulk copy (#96): a person field naming a member notifies nobody.
class Demo::Rows
  def initialize(owner, tables, fields, today:)
    @owner, @tables, @fields, @today = owner, tables, fields, today
  end

  def build
    customers = Demo::Sample.customers(@today, owners: account_owners)
    customer_ids = add("Customers", customers)
    deals = Demo::Sample.deals(@today, customers: customers)
    deal_ids = add("Deals", deals.map { it.except("customer").merge("Customer" => [ customer_ids[it["customer"]] ]) })
    add("Tasks", Demo::Sample.tasks(@today, deals).map { it.except("deal").merge("Deal" => [ deal_ids[it["deal"]] ]) })
  end

  private
    # The people who look after accounts: the workspace's active owners and
    # editors, the one building it first.
    def account_owners
      others = Member.people.active.where(role: %w[owner editor]).where.not(id: @owner.id).order(:id).pluck(:id)
      [ @owner.id, *others ]
    end

    # Adds the rows, values named by field name, and answers their ids in order.
    def add(table, list)
      fields = @fields.fetch(table)
      results = Rows::Write.new(@owner, copy: true).create_rows(@tables.fetch(table), list.map { |values| values.compact.to_h { |name, value| [ fields.fetch(name).key, value ] } })
      refused = results.find { !it.ok? }
      raise Demo::Refused, "#{table}: #{refused.problems.to_sentence}" if refused

      results.map { it.row.id }
    end
end
