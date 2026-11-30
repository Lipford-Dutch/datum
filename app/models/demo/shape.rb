# The sample workspace's fields (Demo), added through Fields::Shape as a
# member adding them would: typed fields, select choices with their colors,
# the links (each with its partner on the other table), the customer's
# industry looked up on Deals, formulas for a deal's weighted value, its
# value once won and whether it is open, and rollups of those onto
# Customers and of open tasks onto Deals.
# Answers { "Table" => { "Field" => field } }.
class Demo::Shape
  # Money computed from money is shown as money, like the currency fields it reads.
  MONEY = { "format" => "currency", "decimals" => 2 }.freeze
  CLOSED = %(OR({Stage} = "Won", {Stage} = "Lost")).freeze

  def initialize(owner, tables)
    @owner, @tables = owner, tables
    @fields = tables.transform_values { |table| { "Name" => table.primary_field } }
  end

  def build
    customers
    deals
    tasks
    computed
    @fields
  end

  private
    def customers
      add "Customers", "Industry", "single_select", "choices" => Demo::Sample.choices(Demo::Sample::INDUSTRIES)
      add "Customers", "Contact", "text"
      add "Customers", "Email", "email"
      add "Customers", "Phone", "phone"
      add "Customers", "Website", "url"
      add "Customers", "Account owner", "person"
      add "Customers", "Customer since", "date"
    end

    def deals
      link "Deals", "Customer", to: "Customers"
      add "Deals", "Stage", "single_select", "choices" => Demo::Sample.choices(Demo::Sample::STAGES)
      add "Deals", "Value", "currency"
      add "Deals", "Probability", "percent"
      add "Deals", "Expected close", "date"
      add "Deals", "Owner", "person"
      add "Deals", "Enquiry", "long_text"
    end

    def tasks
      link "Tasks", "Deal", to: "Deals"
      add "Tasks", "Due", "date"
      add "Tasks", "Assignee", "person"
      add "Tasks", "Priority", "single_select", "choices" => Demo::Sample.choices(Demo::Sample::PRIORITIES)
      add "Tasks", "Done", "checkbox"
      add "Tasks", "Notes", "long_text"
    end

    def computed
      add "Deals", "Weighted value", "formula", "formula" => "{Value} * {Probability} / 100", **MONEY
      add "Deals", "Industry", "lookup", "link" => key("Deals", "Customer"), "field" => key("Customers", "Industry")
      add "Deals", "Won value", "formula", "formula" => %(IF({Stage} = "Won", {Value}, 0)), **MONEY
      add "Deals", "Open", "formula", "formula" => "IF(#{CLOSED}, 0, 1)"
      add "Tasks", "Open", "formula", "formula" => "IF({Done}, 0, 1)"
      add "Deals", "Open tasks", "rollup", "link" => key("Deals", "Tasks"), "field" => key("Tasks", "Open"), "function" => "sum"
      add "Customers", "Won value", "rollup", "link" => key("Customers", "Deals"), "field" => key("Deals", "Won value"), "function" => "sum", **MONEY
      add "Customers", "Open deals", "rollup", "link" => key("Customers", "Deals"), "field" => key("Deals", "Open"), "function" => "sum"
    end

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
