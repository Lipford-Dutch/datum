# What the API sends for each thing, for one reader (access). Values and
# field definitions go out only through Computed::Shown and
# Computed::Reading (via Rows::Json), as for the grid, so a value derived
# from a table the reader may not view is only ever a count.
class Api::Json
  attr_reader :access

  def initialize(access)
    @access = access
    @shown = Computed::Shown.new(access)
    @base_url = Datum::Deployment.new.base_url
  end

  def page_url(page_or_id)
    return unless @base_url && page_or_id

    id = page_or_id.respond_to?(:id) ? page_or_id.id : page_or_id
    "#{@base_url}/pages/#{id}"
  end

  # parent_ids_shown: the parent ids this reader may view (a page shared
  # with them under a page they cannot see is shown at the top: its
  # parent's id is not theirs to learn).
  def page(page, parent_shown: nil)
    parent_shown = page.parent_id.nil? || access.allow?(:view, page.parent) if parent_shown.nil?
    data = {
      "id" => page.id, "kind" => page.kind, "title" => page.title, "parent_id" => (page.parent_id if parent_shown),
      "position" => page.position, "restricted" => page.restricted?, "trashed" => page.trashed?,
      "created_at" => time(page.created_at), "updated_at" => time(page.updated_at)
    }
    if (url = page_url(page))
      data["url"] = url
    end
    data
  end

  # A page with its body: HTML and plain text, each attachment as a short
  # placeholder (a mention by name, a file by its name, an embedded view by
  # its view and table, or "a table you cannot see"), never a signed id.
  def page_with_body(page)
    html = body_html(page)
    page(page).merge("body" => { "html" => html, "text" => ActionText::Content.new(html).to_plain_text }, "body_version" => page.body_version)
  end

  def table(table)
    page(table).merge(
      "fields" => fields(table.fields.to_a),
      "views" => views_of(table)
    )
  end

  def fields(fields) = fields.map { field(it) }

  # A table's views as GET /views/:id answers each one: whether a form's
  # link (form_link) and a view's public link (public_link, #103) are on.
  def views_of(table)
    shared = View.shared_ids(table.views)
    table.views.map { view(it).merge("form_link" => it.form_token_digest.present?, "public_link" => shared.include?(it.id)) }
  end

  # A field the reader may not see the values of (it reads a table they may
  # not view) offers no operators and does not sort: the query refuses both.
  def field(field)
    json = @shown.field(field).as_json
    json = json.merge("operators" => [], "sortable" => false) unless @shown.allowed?(field)
    json.slice("id", "key", "name", "type", "position", "primary", "options", "computed", "system", "operators", "sortable")
      .merge("table_id" => field.table_id)
  end

  def view(view)
    # M7's board and calendar settings name fields by key, never values.
    @shown.view(view).as_json.slice("id", "name", "layout", "position", "filters", "sorts", "group_by", "hidden_fields", "field_order",
      "field_widths", "summaries", "frozen_fields", "row_height", "card_fields", "hidden_columns", "collapsed_columns", "date_field", "end_date_field")
  end

  # Rows of one table, in each field type's JSON form, with the table's
  # id and each row's version (its ETag, for If-Match).
  def rows(rows, fields)
    Rows::Json.rows(rows, fields, access: access).zip(rows).map { |json, row| row_json(json, row) }
  end

  def row(row, fields) = rows([ row ], fields).first

  def comment(comment)
    {
      "id" => comment.id, "page_id" => comment.page_id, "author" => member(comment.member),
      "text" => (comment.body.to_plain_text unless comment.deleted?), "deleted" => comment.deleted?,
      "created_at" => time(comment.created_at), "edited_at" => (time(comment.edited_at) if comment.edited_at)
    }
  end

  # A background task, the same wherever it is answered. These keys and no
  # others: its items and options hold row ids, values and a copy's source.
  def task(task)
    { "id" => task.id, "kind" => task.kind, "state" => task.state, "done" => task.done, "total" => task.total,
      "count" => task.count, "message" => task.message, "by" => task.member_id }
  end

  # Who did something: a member, never their email.
  def member(member)
    return nil unless member

    { "id" => member.id, "name" => member.name, "kind" => member.kind,
      "owner" => (member.agent? && member.owner ? { "id" => member.owner.id, "name" => member.owner.name } : nil) }.compact
  end

  private
    def row_json(json, row)
      json = json.as_json.except("files")
      json.merge("table_id" => row.parent_id, "version" => Rows::Write.version(row), "trashed" => (true if row.trashed?), "url" => page_url(row)).compact
    end

    def time(value) = value&.utc&.iso8601

    # Read as in datum itself: sanitised, and a sentence in place of what is on
    # another site (OutsideMedia), so a program that draws it asks for nothing.
    def body_html(page)
      content = page.body&.body
      return "" unless content

      named = content.render_attachments { |attachment| ERB::Util.html_escape("[#{placeholder(attachment.attachable)}]") }
      html = ApplicationController.helpers.sanitize_action_text_content(named).to_str
      return html unless html.match?(OutsideMedia::MAY_HOLD)

      OutsideMedia.hide(Nokogiri::HTML5.fragment(html), here: @base_url).to_html
    end

    def placeholder(attachable)
      case attachable
      when Member then "@#{attachable.name}"
      when ActiveStorage::Blob then "file: #{attachable.filename}"
      when View
        Embeds.state(attachable, access) == :shown ? "view: #{attachable.name} of #{attachable.table.name}" : "a table you cannot see"
      else "attachment"
      end
    end
end
