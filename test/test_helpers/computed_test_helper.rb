# Customers and Jobs to test links, lookups, rollups and formulas with, built
# through the same objects the app uses (Fields::Shape, Rows::Write):
#
#   Customers: Name, Phone; Jobs (the partner of Jobs' Customer link);
#              Total, the sum of the linked jobs' Amount.
#   Jobs:      Name, Price (currency), Qty (number); Customer (a link to
#              Customers, one row); Customer phone (a lookup); Amount, the
#              formula {Price} * {Qty}.
#
# Rows: Acme Builders and Birch Homes; Deck (12.50 x 4) and Fence (100 x 1),
# both Acme's.
module ComputedTestHelper
  Shop = Struct.new(:customers, :jobs, :fields, :acme, :birch, :deck, :fence, keyword_init: true) do
    def key(name) = fields.fetch(name).key
    def value(row, name) = Page.find(row.id).values[key(name)]
  end

  def create_shop(member = members(:owner))
    customers = Page.add_table(created_by: member, title: "Customers")
    jobs = Page.add_table(created_by: member, title: "Jobs")
    fields = { "Customer name" => customers.fields.first, "Job name" => jobs.fields.first }
    fields["Phone"] = add_field(customers, "Phone", "phone", member: member)
    fields["Price"] = add_field(jobs, "Price", "currency", member: member)
    fields["Qty"] = add_field(jobs, "Qty", "number", member: member)
    fields["Customer"] = add_field(jobs, "Customer", "link", { "table" => customers.id, "many" => false }, member: member)
    fields["Jobs"] = customers.fields.reload.find { it.name == "Jobs" }
    fields["Customer phone"] = add_field(jobs, "Customer phone", "lookup",
      { "link" => fields["Customer"].key, "field" => fields["Phone"].key }, member: member)
    fields["Amount"] = add_field(jobs, "Amount", "formula", { "formula" => "{Price} * {Qty}", "decimals" => 2 }, member: member)
    fields["Total"] = add_field(customers, "Total", "rollup",
      { "link" => fields["Jobs"].key, "field" => fields["Amount"].key, "function" => "sum" }, member: member)

    write = Rows::Write.new(member)
    acme = write.create(customers, fields["Customer name"].key => "Acme Builders", fields["Phone"].key => "555 0100").row
    birch = write.create(customers, fields["Customer name"].key => "Birch Homes", fields["Phone"].key => "555 0199").row
    deck = write.create(jobs, fields["Job name"].key => "Deck", fields["Price"].key => "12.50", fields["Qty"].key => "4",
      fields["Customer"].key => [ acme.id ]).row
    fence = write.create(jobs, fields["Job name"].key => "Fence", fields["Price"].key => "100", fields["Qty"].key => "1",
      fields["Customer"].key => [ acme.id ]).row
    Shop.new(customers: customers, jobs: jobs, fields: fields, acme: acme, birch: birch, deck: deck, fence: fence)
  end

  # Writes values by field name, failing on a refusal.
  def write_values(shop, row, values, member: members(:owner))
    result = Rows::Write.new(member).update(Page.find(row.id), values.transform_keys { shop.key(it) })
    assert result.ok?, result.problems.to_sentence
    result
  end
end

ActiveSupport.on_load(:active_support_test_case) { include ComputedTestHelper }
