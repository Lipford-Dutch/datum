# What every API action object shares: the member acting (an agent), the
# one access check for them, and finding a page they may use, which answers
# the same 404 whether the page does not exist or they may not see it.
class Api::Base
  attr_reader :member, :access

  def initialize(member)
    @member = member
    @access = Access.new(member)
  end

  private
    def json = @json ||= Api::Json.new(access)

    def input(hash) = hash.is_a?(Api::Input) ? hash : Api::Input.new(hash || {})

    # A page this member may use at level, of kind when given; otherwise 404.
    def find_page(level, id, kind: nil)
      page = Page.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
      raise Api::Error.not_found unless page && (kind.nil? || page.kind == kind.to_s) && access.allow?(level, page)

      page
    end

    def find_table(level, id) = find_page(level, id, kind: :table)
    def find_row(level, id) = find_page(level, id, kind: :row)

    # A field of a table this member may use at level; otherwise 404.
    def find_field(level, id)
      field = Field.find_by(id: id) if id.is_a?(Integer) || id.to_s.match?(/\A\d{1,18}\z/)
      raise Api::Error.not_found("There is no such field, or you do not have access to it.") unless field

      table = Page.find_by(id: field.table_id)
      raise Api::Error.not_found("There is no such field, or you do not have access to it.") unless table && access.allow?(level, table)

      field.table = table
      field
    end

    def refuse!(problems) = raise(Api::Error.invalid(problems))
end
