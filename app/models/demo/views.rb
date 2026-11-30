# The sample workspace's views on Jobs (Demo), through Views::Edit: the
# open jobs by start date (the Welcome page shows it), a board by status, a
# calendar by start and finish, and a request form for the public. The
# form's public link stays off until an owner or editor switches it on.
# Answers { open:, board:, calendar:, form: }.
class Demo::Views
  REQUEST_FIELDS = [ "Name", "Start" ].freeze

  def initialize(owner, tables, fields)
    @owner, @jobs, @fields = owner, tables.fetch("Jobs"), fields.fetch("Jobs")
  end

  def build
    done = @fields["Status"].value_type.choices.find { it["name"] == "Done" }.fetch("id")
    views = {
      open: add("layout" => "grid", "name" => "Open jobs", "filters" => [ { "field" => key("Status"), "op" => "is_not", "value" => done } ],
        "sorts" => [ { "field" => key("Start"), "direction" => "asc" } ], "hidden_fields" => [ key("Finish"), key("Tasks"), key("Materials") ]),
      board: add("layout" => "board", "name" => "Jobs by status", "group_by" => { "field" => key("Status"), "direction" => "asc" },
        "card_fields" => [ key("Customer"), key("Start"), key("Price") ]),
      calendar: add("layout" => "calendar", "name" => "Calendar", "date_field" => key("Start"), "end_date_field" => key("Finish"),
        "card_fields" => [ key("Customer") ]),
      form: add("layout" => "form", "name" => "Job request")
    }
    shape_form(views[:form])
    views
  end

  private
    def edit = Views::Edit.new(@owner, @jobs)

    def add(settings)
      result = edit.create(settings)
      raise Demo::Refused, "#{settings["name"]}: #{result.problems.to_sentence}" unless result.ok?

      result.view
    end

    # The form asks for what needs doing and when, and nothing about the workspace.
    def shape_form(view)
      changes = [ { "title" => "Ask for a job", "intro" => "Tell us what needs doing and when suits you. We will call you back to agree a price.",
        "message" => "Thank you. We have your request and will be in touch." } ]
      changes << { "field" => { "key" => key("Name"), "label" => "What needs doing?", "required" => true } }
      changes << { "field" => { "key" => key("Start"), "label" => "When would you like it started?" } }
      @fields.each_value { changes << { "field" => { "key" => it.key, "shown" => false } } unless REQUEST_FIELDS.include?(it.name) }
      changes.each do |form|
        result = edit.update(view, "form" => form)
        raise Demo::Refused, "Job request: #{result.problems.to_sentence}" unless result.ok?
      end
    end

    def key(name) = @fields.fetch(name).key
end
