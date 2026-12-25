# Pages through the API: the tree the agent may see, one page with its body,
# adding a page or a table, renaming, moving, and moving to the trash. Each
# asks Access, as the page screens do; a row's title and trash go through
# Rows::Write.
class Api::Pages < Api::Base
  KINDS = %w[page table].freeze

  answers_with_tasks :update, :trash # a row's title and trash reach the rows linked to it

  # Every page and table the member may see (never rows), by parent and
  # position, or with parent_id the children of one page ("top" for the
  # top level), in their order.
  def list(params)
    params = input(params).only!(%w[parent_id offset limit])
    paging = Api::Paging.new(params)
    scope =
      if params.key?("parent_id")
        parent = params["parent_id"].to_s == "top" ? nil : find_page(:view, params["parent_id"])
        raise Api::Error.not_found if parent&.row?
        access.children_of(parent)
      else
        access.visible.order(:parent_id, :position, :id)
      end
    pages = paging.page(scope).to_a
    parents = parents_shown(pages)
    paging.list(pages.map { json.page(it, parent_shown: it.parent_id.nil? || parents.include?(it.parent_id)) }, scope.count)
  end

  def read(id)
    { "data" => json.page_with_body(find_page(:view, id)) }
  end

  # { title, parent_id, kind: page | table }
  def create(params)
    params = input(params).only!(%w[title parent_id kind])
    title = params.string("title", maximum: Page::TITLE_MAXIMUM) || ""
    kind = params.string("kind") || "page"
    refuse!([ { "message" => "kind must be page or table.", "field" => "kind" } ]) unless kind.in?(KINDS)
    parent = parent_from(params)
    page = kind == "table" ? Page.add_table(created_by: member, parent: parent, title: title) : Page.add(created_by: member, parent: parent, title: title)
    { "data" => json.page_with_body(page) }
  rescue Page::Tree::InvalidMove => error
    refuse!([ "#{error.message}." ])
  end

  # { title } renames; { parent_id, before_id } moves (before_id: a sibling
  # to land before, "first", or none for last); { body, body_version } updates
  # the page body (markdown or sanitized HTML). A move that changes who can
  # see the page needs sharing_confirmed: true, as the web's dialog does.
  # All or nothing: the body version is checked first, and the rename, the
  # move and the body are written in one transaction, so a refusal (a 409
  # for a stale body_version) leaves the page as it was.
  def update(id, params)
    params = input(params).only!(%w[title parent_id before_id sharing_confirmed switch_off_links body body_version])
    page = find_page(:edit, id)
    title = params.string("title", maximum: Page::TITLE_MAXIMUM) if params.key?("title")
    if params.key?("body")
      version = body_version_from(params, page)
      html = body_html_from_value(params["body"])
    elsif params.key?("body_version")
      params.integer("body_version", range: 0..10_000_000)
    end
    Page.transaction do
      stale! if html && version.to_s != page.reload.body_version.to_s
      rename(page, title) if params.key?("title")
      move(page, params) if params.key?("parent_id") || params.key?("before_id")
      write_body(page, html, version: version) if html
    end
    read(page.id)
  end

  # Replaces a page's body with markdown or sanitized HTML.
  # { markdown | html, body_version? } (or If-Match version).
  def update_body(id, params, version: nil)
    page = find_page(:edit, id)
    params = input(params).only!(%w[markdown html body_version])
    has_md = params.key?("markdown")
    has_html = params.key?("html")
    refuse!([ "Send either markdown or html, not both." ]) if has_md && has_html
    refuse!([ "Send markdown or html for the page body." ]) unless has_md || has_html

    html =
      if has_md
        Page::Body::Markdown.to_html(params.string("markdown", required: true))
      else
        Page::Body::Markdown.sanitize_html(params.string("html", required: true))
      end
    expected = params.key?("body_version") ? params.integer("body_version", range: 0..10_000_000, required: true) : (version || page.body_version)
    write_body(page, html, version: expected)
    read(page.id)
  end

  # Attachments (files) held by a page's body or row attachment fields.
  def attachments(id)
    page = find_page(:view, id)
    blobs = []
    if page.body&.body
      blobs.concat(page.body.body.attachables.grep(ActiveStorage::Blob))
    end
    if page.row? && page.files.attached?
      blobs.concat(page.files.map(&:blob))
    end
    items = blobs.uniq(&:id).map do |blob|
      {
        "id" => blob.id,
        "filename" => blob.filename.to_s,
        "content_type" => blob.content_type.to_s,
        "byte_size" => blob.byte_size,
        "created_at" => blob.created_at&.utc&.iso8601
      }
    end
    { "data" => items, "total" => items.size }
  end

  def trash(id)
    page = find_page(:edit, id)
    if page.row?
      result = Rows::Write.new(member).trash(page)
      refuse!(result.problems) unless result.ok?
    else
      page.trash(by: member)
    end
    { "data" => json.page(page.reload) }
  rescue Page::Trash::Locked => locked
    refuse!([ locked.message ])
  end

  private
    def parent_from(params)
      return find_parent(nil) unless params.key?("parent_id") && !params["parent_id"].nil?

      find_parent(params["parent_id"])
    end

    # A page to add under or move into, which the member may edit; nil is the top level.
    def find_parent(id)
      return find_page(:edit, id) unless id.nil?
      raise Api::Error.not_found("You may not add pages at the top level.") unless access.allow?(:edit, nil)

      nil
    end

    def rename(page, title)
      refuse!([ { "message" => "title is needed.", "field" => "title" } ]) if title.nil?
      if page.row?
        result = Rows::Write.new(member).update(page, { page.table.primary_field.key => title })
        refuse!(result.problems) unless result.ok?
      else
        refuse!(page.errors.full_messages.map { "#{it}." }) unless page.update(title: title)
      end
    end

    def move(page, params)
      refuse!([ "A row moves only within its table: use the grid." ]) if page.row?

      parent = params.key?("parent_id") ? find_parent(params["parent_id"]) : page.parent && find_page(:edit, page.parent_id)
      confirmed = params.boolean("sharing_confirmed") || false
      unless confirmed
        notice = Sharing.move_notice(page, parent, member: member)
        refuse!([ "Moving #{page.name} there changes who can see it. #{notice.join(" ")} Send \"sharing_confirmed\": true to move it anyway." ]) if notice.any?
      end
      page.move_to(parent: parent, before: before_in(page, parent, params["before_id"]), sharing_confirmed: confirmed,
        switch_off_links: params.boolean("switch_off_links") || false, by: member)
    rescue Page::Tree::InvalidMove => error
      refuse!([ "#{error.message}." ])
    end

    # The sibling to land before: one the member can see, never just any id.
    def before_in(page, parent, before_id)
      return if before_id.nil?

      siblings = access.children_of(parent).where.not(id: page.id)
      before_id.to_s == "first" ? siblings.first : siblings.find_by(id: before_id.to_s)
    end

    # Of these pages' parents, the ids the member may view, in one query.
    def parents_shown(pages)
      ids = pages.filter_map(&:parent_id).uniq
      ids.empty? ? Set.new : access.visible.where(id: ids).pluck(:id).to_set
    end

    def body_version_from(params, page)
      params.key?("body_version") ? params.integer("body_version", range: 0..10_000_000, required: true) : page.body_version
    end

    def body_html_from_value(value)
      case value
      when String
        Page::Body::Markdown.to_html(value)
      when Hash
        inner = input(value).only!(%w[markdown html])
        has_md = inner.key?("markdown")
        has_html = inner.key?("html")
        refuse!([ { "message" => "body must have markdown or html, not both.", "field" => "body" } ]) if has_md && has_html
        refuse!([ { "message" => "body must have markdown or html.", "field" => "body" } ]) unless has_md || has_html
        has_md ? Page::Body::Markdown.to_html(inner.string("markdown", required: true)) : Page::Body::Markdown.sanitize_html(inner.string("html", required: true))
      else
        refuse!([ { "message" => "body must be text or an object with markdown or html.", "field" => "body" } ])
      end
    end

    def write_body(page, html, version:)
      unless page.update_body(html, version: version, session: nil, member: member)
        refuse!(page.errors.full_messages.map { "#{it}." })
      end
    rescue Page::Body::Stale
      stale!
    end

    def stale!
      raise Api::Error.invalid(
        [ "Someone else changed this page while you were writing. Read it again to see their change." ],
        status: 409, code: "conflict", retryable: true
      )
    end
end
