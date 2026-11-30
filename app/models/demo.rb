# The sample workspace, Jobs tracker (docs/PLAN.md §8): a Welcome page with
# the tables Customers, Jobs, Tasks and Materials under it, their links, a
# lookup, two rollups, formulas, a board, a calendar, a request form, a rule
# that tells the owner when a job is done, and an embedded view. Built for an
# owner by `bin/datum demo` or the button on a fresh workspace's home page,
# through the objects a member's clicks use (Page.add_table, Fields::Shape,
# Rows::Write, Views::Edit, Rules::Edit, the body's save), so it is ordinary
# data: anything in it can be changed or trashed.
#
# What it made is kept on the Workspace (Workspace#demo: the ids of its
# pages, tables, rows, fields, views and rules), so removing it
# (Demo::Removal) removes that and nothing a member added.
class Demo
  class Refused < StandardError; end

  WELCOME = "Welcome".freeze
  RULE = "Tell the owner when a job is done".freeze
  ALREADY = "The sample workspace is already here. Remove it first to build it again.".freeze

  attr_reader :owner

  # What the sample made, by kind ("pages", "tables", "rows", "fields",
  # "views", "rules"), as lists of ids.
  def self.made = Workspace.current.demo.to_h

  def self.ids(kind) = Array(made[kind])

  def self.present? = Page.where(id: ids("pages")).exists?

  # The Welcome page, while it is still there.
  def self.welcome = Page.find_by(id: ids("pages").first)

  def initialize(owner)
    raise Refused, "Only an owner can add or remove the sample workspace." unless owner&.owner?

    @owner = owner
  end

  # Builds it all in one transaction, so a failure leaves nothing, and
  # claims it inside that transaction, read uncached: SQLite begins it
  # IMMEDIATE, so of two builds at once the second waits for the first and
  # then finds it there. Answers the Welcome page.
  def build
    Page.transaction do
      Page.uncached { raise Refused, ALREADY if self.class.present? }

      welcome = Page.add(created_by: owner, title: WELCOME)
      tables = %w[Customers Jobs Tasks Materials].to_h { [ it, Page.add_table(created_by: owner, parent: welcome, title: it) ] }
      fields = Demo::Shape.new(owner, tables).build
      Demo::Rows.new(owner, tables, fields, today: Datum.now.to_date).build
      views = Demo::Views.new(owner, tables, fields).build
      add_rule(tables.fetch("Jobs"), fields.fetch("Jobs").fetch("Status"))
      write_welcome(welcome, views)
      remember(welcome, tables.values)
      welcome
    end
  end

  private
    # When a job's Status becomes Done, the owner is told (M12), through the
    # object the rule screen uses. Added after the rows, so building the
    # sample does not notify for every job already done. It has a name of
    # its own, so it reads the same to everyone who sees it.
    def add_rule(jobs, status)
      result = Rules::Edit.new(owner, jobs).create(
        "name" => RULE, "trigger" => "changed", "watch_field" => status.key, "op" => "is", "value" => "Done",
        "action" => "notify", "notify" => "member:#{owner.id}", "message" => "{Name} is done.")
      raise Refused, "#{RULE}: #{result.problems.to_sentence}" unless result.ok?
    end

    # The body says what the workspace is, in plain words, and shows the open jobs.
    def write_welcome(welcome, views)
      embed = %(<action-text-attachment sgid="#{views.fetch(:open).attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>)
      actor = Data.define(:member, :id).new(member: owner, id: nil)
      saved = welcome.update_body(Demo::Welcome.html(embed), version: welcome.body_version, session: actor)
      raise Refused, welcome.errors.full_messages.to_sentence unless saved
    end

    def remember(welcome, tables)
      table_ids = tables.map(&:id)
      Workspace.current.update!(demo: {
        "pages" => [ welcome.id, *table_ids ], "tables" => table_ids,
        "rows" => Page.rows.where(parent_id: table_ids).pluck(:id),
        "fields" => Field.where(table_id: table_ids).pluck(:id),
        "views" => View.where(table_id: table_ids).pluck(:id),
        "rules" => Rule.where(table_id: table_ids).pluck(:id)
      })
    end
end
