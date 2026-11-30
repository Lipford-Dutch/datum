# The sample workspace, Jobs tracker (docs/PLAN.md §8): a Welcome page with
# the tables Customers, Jobs, Tasks and Materials under it, their links, a
# lookup, two rollups, formulas, a board, a calendar, a request form and an
# embedded view. Built for an owner by `bin/datum demo` or the button on a
# fresh workspace's home page, through the objects a member's clicks use
# (Page.add_table, Fields::Shape, Rows::Write, Views::Edit, the body's
# save), so it is ordinary data: anything in it can be changed or trashed.
# The pages it made are kept on the Workspace, and remove deletes them for
# good in one step, with everything under them.
class Demo
  class Refused < StandardError; end

  WELCOME = "Welcome".freeze

  attr_reader :owner

  def self.present? = Workspace.current.demo_page_ids.any? { Page.exists?(id: it) }

  # The Welcome page, while it is still there.
  def self.welcome = Page.find_by(id: Workspace.current.demo_page_ids.first)

  def initialize(owner)
    raise Refused, "Only an owner can add or remove the sample workspace." unless owner&.owner?

    @owner = owner
  end

  # Builds it all in one transaction, so a failure leaves nothing. Answers
  # the Welcome page.
  def build
    raise Refused, "The sample workspace is already here. Remove it first to build it again." if self.class.present?

    Page.transaction do
      welcome = Page.add(created_by: owner, title: WELCOME)
      tables = %w[Customers Jobs Tasks Materials].to_h { [ it, Page.add_table(created_by: owner, parent: welcome, title: it) ] }
      fields = Demo::Shape.new(owner, tables).build
      Demo::Rows.new(owner, tables, fields, today: Datum.now.to_date).build
      views = Demo::Views.new(owner, tables, fields).build
      # M12: the rule "when Status becomes Done, notify the owner" is added here once rules land.
      write_welcome(welcome, views)
      Workspace.current.update!(demo_page_ids: [ welcome.id, *tables.values.map(&:id) ])
      welcome
    end
  end

  # Deletes every page it made, and everything under them, for good.
  def remove
    workspace = Workspace.current
    Page.transaction do
      pages = Page.where(id: workspace.demo_page_ids).index_by(&:id)
      workspace.demo_page_ids.filter_map { pages[it] }.each { Page.find_by(id: it.id)&.destroy_for_good(by: owner) }
      workspace.update!(demo_page_ids: [])
    end
  end

  private
    # The body says what the workspace is, in plain words, and shows the open jobs.
    def write_welcome(welcome, views)
      embed = %(<action-text-attachment sgid="#{views.fetch(:open).attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>)
      actor = Data.define(:member, :id).new(member: owner, id: nil)
      saved = welcome.update_body(Demo::Welcome.html(embed), version: welcome.body_version, session: actor)
      raise Refused, welcome.errors.full_messages.to_sentence unless saved
    end
end
