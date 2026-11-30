# Comments through the API: a page's comments (rows and tables are pages),
# oldest first, and adding one through Comments::Write. The body is plain
# text; each line becomes a paragraph.
class Api::Comments < Api::Base
  MAXIMUM_TEXT = 20_000

  def list(page_id, params)
    params = input(params).only!(%w[offset limit])
    page = find_page(:view, page_id)
    paging = Api::Paging.new(params)
    scope = page.comments.includes(:rich_text_body, member: :owner)
    paging.list(paging.page(scope).map { json.comment(it) }, page.comments.count)
  end

  def read(id)
    comment = Comment.find_by(id: id) if id.is_a?(Integer)
    raise Api::Error.not_found("There is no such comment, or you do not have access to it.") unless comment && access.allow?(:view, comment.page)

    { "data" => json.comment(comment) }
  end

  # { text }
  def create(page_id, params)
    params = input(params).only!(%w[text])
    page = find_page(:view, page_id)
    text = params.string("text", required: true, maximum: MAXIMUM_TEXT)
    result = Comments::Write.new(member).create(page, html(text))
    refuse!(result.problems) unless result.ok?
    { "data" => json.comment(result.comment) }
  end

  private
    def html(text)
      text.to_s.split(/\r?\n/).map { "<p>#{ERB::Util.html_escape(it)}</p>" }.join
    end
end
