# The sample workspace's fields (Demo), added through Fields::Shape as a
# member adding them would: typed fields, the links (each with its partner
# on the other table), the customer's phone looked up on Jobs, material cost
# rolled up onto Jobs and job prices onto Customers, and formulas for each
# material's cost and each job's margin. Answers { "Table" => { "Field" => field } }.
class Demo::Shape
  # Money computed from money is shown as money, like the currency fields it reads.
  MONEY = { "format" => "currency", "decimals" => 2 }.freeze

  def initialize(owner, tables)
    @owner, @tables = owner, tables
    @fields = tables.transform_values { |table| { "Name" => table.primary_field } }
  end

  def build
    add "Customers", "Phone", "phone"
    add "Customers", "Email", "email"
    add "Customers", "Address", "text"
    add "Jobs", "Status", "single_select", "choices" => Demo::Sample::STATUSES.map { { "name" => it } }
    add "Jobs", "Start", "date"
    add "Jobs", "Finish", "date"
    add "Jobs", "Price", "currency"
    link "Jobs", "Customer", to: "Customers"
    link "Tasks", "Job", to: "Jobs"
    add "Tasks", "Done", "checkbox"
    add "Tasks", "Due", "date"
    link "Materials", "Job", to: "Jobs"
    add "Materials", "Qty", "number"
    add "Materials", "Unit cost", "currency"
    add "Materials", "Cost", "formula", "formula" => "{Qty} * {Unit cost}", **MONEY
    add "Jobs", "Customer phone", "lookup", "link" => key("Jobs", "Customer"), "field" => key("Customers", "Phone")
    add "Jobs", "Material cost", "rollup", "link" => key("Jobs", "Materials"), "field" => key("Materials", "Cost"), "function" => "sum", **MONEY
    add "Jobs", "Margin", "formula", "formula" => "{Price} - {Material cost}", **MONEY
    add "Customers", "Job total", "rollup", "link" => key("Customers", "Jobs"), "field" => key("Jobs", "Price"), "function" => "sum", **MONEY
    @fields
  end

  private
    def add(table, name, type, options = {})
      result = Fields::Shape.new(@owner, @tables.fetch(table)).add(name: name, type: type, options: options)
      raise Demo::Refused, "#{table} #{name}: #{result.problems.to_sentence}" unless result.ok?

      @fields[table][name] = result.field
    end

    # A link and the partner it makes on the other table, named for this table.
    def link(table, name, to:)
      field = add(table, name, "link", "table" => @tables.fetch(to).id, "many" => false)
      @fields[to][table] = Field.find(field.reload.options["partner"])
    end

    def key(table, name) = @fields.fetch(table).fetch(name).key
end
