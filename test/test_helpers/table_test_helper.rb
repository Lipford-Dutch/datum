# A table to test with, built through the same objects the app uses:
# Jobs, at the top level, with Name (primary), Price (currency, 2 places)
# and Status (Open, Done), and two rows, Roof and Fence. title and names
# rename the table and its two rows (docs/API.md's Orders: Website, Brochure).
module TableTestHelper
  Jobs = Struct.new(:table, :name, :price, :status, :roof, :fence, keyword_init: true) do
    def open = status.value_type.choices.first["id"]
    def done = status.value_type.choices.second["id"]
  end

  def create_jobs_table(member = members(:owner), parent: nil, title: "Jobs", names: %w[Roof Fence])
    table = Page.add_table(created_by: member, parent: parent, title: title)
    shape = Fields::Shape.new(member, table)
    price = shape.add(name: "Price", type: "currency").field
    status = shape.add(name: "Status", type: "single_select", options: { choices: %w[Open Done] }).field
    name = table.fields.reload.first
    write = Rows::Write.new(member)
    roof = write.create(table, name.key => names.first, price.key => "1200", status.key => "Open").row
    fence = write.create(table, name.key => names.second, price.key => "450.50", status.key => "Done").row
    Jobs.new(table: table, name: name, price: price, status: status, roof: roof, fence: fence)
  end

  # Adds a field through Fields::Shape and returns it, failing on a refusal.
  def add_field(table, name, type, options = {}, member: members(:owner))
    result = Fields::Shape.new(member, table).add(name: name, type: type, options: options)
    assert result.ok?, result.problems.to_sentence
    result.field
  end
end

ActiveSupport.on_load(:active_support_test_case) { include TableTestHelper }
