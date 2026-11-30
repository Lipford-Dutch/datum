# The sample workspace's views (Demo), through Views::Edit: the deals as a
# board by stage, first on Deals so the table opens on it (the Welcome page
# shows it too), and a "New lead" form for the public, whose link stays off
# until an owner or editor switches it on; the open tasks by due date and
# a calendar of them; the customers grouped by industry.
# Answers { pipeline:, lead_form:, open_tasks:, calendar:, by_industry: }.
class Demo::Views
  LEAD_FIELDS = [ "Name", "Enquiry" ].freeze

  def initialize(owner, tables, fields)
    @owner, @tables, @fields = owner, tables, fields
  end

  def build
    views = {
      pipeline: add("Deals", "layout" => "board", "name" => "Pipeline", "group_by" => { "field" => key("Deals", "Stage"), "direction" => "asc" },
        "card_fields" => [ key("Deals", "Customer"), key("Deals", "Value"), key("Deals", "Expected close"), key("Deals", "Owner") ]),
      lead_form: add("Deals", "layout" => "form", "name" => "New lead"),
      open_tasks: add("Tasks", "layout" => "grid", "name" => "Open tasks", "filters" => [ { "field" => key("Tasks", "Done"), "op" => "is", "value" => false } ],
        "sorts" => [ { "field" => key("Tasks", "Due"), "direction" => "asc" } ], "hidden_fields" => [ key("Tasks", "Done"), key("Tasks", "Open") ]),
      calendar: add("Tasks", "layout" => "calendar", "name" => "Calendar", "date_field" => key("Tasks", "Due"),
        "card_fields" => [ key("Tasks", "Assignee") ]),
      by_industry: add("Customers", "layout" => "grid", "name" => "By industry", "group_by" => { "field" => key("Customers", "Industry"), "direction" => "asc" },
        "sorts" => [ { "field" => key("Customers", "Name"), "direction" => "asc" } ])
    }
    first(views[:pipeline])
    shape_form(views[:lead_form])
    views
  end

  private
    def edit(table) = Views::Edit.new(@owner, @tables.fetch(table))

    def add(table, settings)
      result = edit(table).create(settings)
      raise Demo::Refused, "#{settings["name"]}: #{result.problems.to_sentence}" unless result.ok?

      result.view
    end

    # Deals opens on its board.
    def first(view)
      table = @tables.fetch("Deals")
      edit("Deals").move(view, before: table.views.ordered.first)
    end

    # The form asks what the lead wants and how to reach them, and nothing
    # about the workspace. The rule "Enquiries start as leads" puts what it
    # sends at the stage Lead.
    def shape_form(view)
      changes = [ { "title" => "Tell us what you need", "intro" => "#{Demo::Sample::COMPANY} sets up the websites and software small businesses run on. Tell us what you are after and we will be in touch within a working day.",
        "message" => "Thank you. We have your enquiry and will be in touch soon." } ]
      changes << { "field" => { "key" => key("Deals", "Name"), "label" => "What can we help with?", "required" => true } }
      changes << { "field" => { "key" => key("Deals", "Enquiry"), "label" => "Tell us about your business, and how to reach you", "required" => true } }
      @fields.fetch("Deals").each_value { changes << { "field" => { "key" => it.key, "shown" => false } } unless LEAD_FIELDS.include?(it.name) }
      changes.each do |form|
        result = edit("Deals").update(view, "form" => form)
        raise Demo::Refused, "New lead: #{result.problems.to_sentence}" unless result.ok?
      end
    end

    def key(table, name) = @fields.fetch(table).fetch(name).key
end
