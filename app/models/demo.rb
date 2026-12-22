# The sample workspace, a small-business hub (docs/PLAN.md §8): a Welcome
# page with the tables Customers, Deals and Tasks under it, their links, a
# lookup, rollups, formulas, a board, a calendar, a grouped grid, a lead
# form, two rules (enquiries start as leads; the owner hears when a deal is
# won) and embedded views. Built for an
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
  LEADS_RULE = "Enquiries start as leads".freeze
  WON_RULE = "Tell the owner when a deal is won".freeze
  ALREADY = "The sample workspace is already here. Remove it first to build it again.".freeze
  CLAIM = "building".freeze # Workspace#demo's key while a build runs, its value when it began
  CLAIM_LASTS = 10.minutes  # a claim older than this is a build that died with its process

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

  # Builds it all in one transaction, so a failure leaves nothing. It is
  # claimed first, in a short transaction of its own: a second build sees
  # the claim at once, without waiting for the first's long write, and
  # answers that the sample is already here. A build that fails lets its
  # claim go; one that succeeds replaces it with what it made. Answers the
  # Welcome page.
  def build
    claim
    begin
      Page.transaction do
        Page.uncached { raise Refused, ALREADY if self.class.present? }

        welcome = Page.add(created_by: owner, title: WELCOME)
        tables = %w[Customers Deals Tasks].to_h { [ it, Page.add_table(created_by: owner, parent: welcome, title: it) ] }
        fields = Demo::Shape.new(owner, tables).build
        Demo::Rows.new(owner, tables, fields, today: Datum.now.to_date).build
        views = Demo::Views.new(owner, tables, fields).build
        add_rules(tables.fetch("Deals"), fields.fetch("Deals"))
        write_welcome(welcome, views)
        remember(welcome, tables.values)
        welcome
      end
    rescue Exception
      release
      raise
    end
  end

  private
    # Whether the sample is here or a build of it is under way, read without
    # waiting for a write (a build's long transaction holds the write lock).
    def claimed?
      Page.uncached { self.class.present? || claim_began&.after?(CLAIM_LASTS.ago) }
    end

    def claim_began
      Time.iso8601(Workspace.first&.demo.to_h[CLAIM].to_s)
    rescue ArgumentError
      nil
    end

    # Claims the build, refusing when it is claimed or built already. Read
    # first, so a build under way is answered at once; asked again inside
    # the short write, as two builds can both have read it free. Waiting
    # for that write past SQLite's busy timeout means another build holds
    # it: asked once more, it is answered as already here too.
    def claim
      raise Refused, ALREADY if claimed?

      @claim = Time.current.iso8601(6)
      Page.transaction do
        raise Refused, ALREADY if claimed?

        Workspace.current.update!(demo: { CLAIM => @claim })
      end
    rescue ActiveRecord::StatementTimeout
      raise Refused, ALREADY if claimed?

      raise
    end

    # A failed build's claim goes, if it is still this build's.
    def release
      Page.transaction do
        workspace = Workspace.first
        workspace.update!(demo: {}) if workspace&.demo.to_h == { CLAIM => @claim }
      end
    end

    # Two rules on Deals (M12), through the object the rule screen uses:
    # what the New lead form sends (an enquiry, no stage) starts at Lead,
    # and a deal's owner is told when it is won. Added after the rows, so
    # building the sample sets off neither. Each has a name of its own, so
    # it reads the same to everyone who sees it.
    def add_rules(deals, fields)
      add_rule(deals, "name" => LEADS_RULE, "trigger" => "changed", "watch_field" => fields.fetch("Enquiry").key, "op" => "is_not_empty",
        "action" => "set_field", "set_field" => fields.fetch("Stage").key, "set_value" => "Lead")
      add_rule(deals, "name" => WON_RULE, "trigger" => "changed", "watch_field" => fields.fetch("Stage").key, "op" => "is", "value" => "Won",
        "action" => "notify", "notify" => "field:#{fields.fetch("Owner").key}", "message" => "{Name} is won. Time to send the welcome pack.")
    end

    def add_rule(deals, settings)
      result = Rules::Edit.new(owner, deals).create(settings)
      raise Refused, "#{settings["name"]}: #{result.problems.to_sentence}" unless result.ok?
    end

    # The body says what the workspace is, in plain words, and shows the
    # deals board and the open tasks.
    def write_welcome(welcome, views)
      embed = ->(view) { %(<action-text-attachment sgid="#{view.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>) }
      actor = Data.define(:member, :id).new(member: owner, id: nil)
      saved = welcome.update_body(Demo::Welcome.html(pipeline: embed.(views.fetch(:pipeline)), tasks: embed.(views.fetch(:open_tasks))), version: welcome.body_version, session: actor)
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
