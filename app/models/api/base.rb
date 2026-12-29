# What every API action object shares: the member acting (an agent), the
# one access check for them, and finding a page they may use, which answers
# the same 404 whether the page does not exist or they may not see it.
class Api::Base
  attr_reader :member, :access

  # The answers of these methods name the background tasks they started
  # (with_tasks).
  def self.answers_with_tasks(*names)
    prepend(Module.new { names.each { |name| define_method(name) { |*args, **options| with_tasks { super(*args, **options) } } } })
  end

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  private
    def json = @json ||= Api::Json.new(access)

    def input(hash) = hash.is_a?(Api::Input) ? hash : Api::Input.new(hash || {})

    def record_id?(id) = id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)

    # A page this member may use at level, of kind when given; otherwise 404.
    def find_page(level, id, kind: nil)
      page = Page.find_by(id: id) if record_id?(id)
      raise Api::Error.not_found unless page && (kind.nil? || page.kind == kind.to_s) && access.allow?(level, page)

      page
    end

    def find_table(level, id) = find_page(level, id, kind: :table)
    def find_row(level, id) = find_page(level, id, kind: :row)

    # A field of a table this member may use at level; otherwise 404.
    def find_field(level, id)
      field = Field.find_by(id: id) if record_id?(id)
      raise Api::Error.not_found("There is no such field, or you do not have access to it.") unless field

      table = Page.find_by(id: field.table_id)
      raise Api::Error.not_found("There is no such field, or you do not have access to it.") unless table && access.allow?(level, table)

      field.table = table
      field
    end

    # The block's answer, with the background tasks it started: "task", the
    # first, and "tasks", all of them, when there are several. Only those on
    # tables this member may view, the ones they may read (Api::Tasks). A
    # refusal names them too: an earlier part of the change may be saved.
    def with_tasks(&)
      started = []
      BulkTask.collecting(started, &).merge(named(started))
    rescue Api::Error, Access::Denied, ActiveRecord::RecordNotFound => refusal
      refusal = Api::Error.not_found unless refusal.is_a?(Api::Error) # as the API answers them
      refusal.tasks = named(started)
      raise refusal
    end

    def named(started)
      tasks = started.sort_by(&:id).select { access.allow?(:view, it.table) }.map { json.task(it) }
      { "task" => tasks.first, "tasks" => (tasks if tasks.many?) }.compact
    end

    def refuse!(problems) = raise(Api::Error.invalid(problems))
end
