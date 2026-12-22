require "zip"

# The whole workspace as files in a zip (M13), as an owner sees it, outside
# the trash:
#
#   manifest.json            the datum version, when, the tree of pages and
#                            tables (each with its folder), and the members by
#                            name and role (no emails, password digests, tokens
#                            or other secrets)
#   pages/<id> <title>/      a page: page.html, page.md, and files/ with the
#                            files its body holds
#   tables/<id> <title>/     a table: rows.csv (every field, a row id first),
#                            table.json (fields, views, links by row id,
#                            formulas in canonical and display form), notes.html
#                            and notes.md when it has notes, files/<row id>/ for
#                            the rows' attachments, rows/<row id>/ for a row
#                            with a body (page.html, page.md, files/)
#
# It is a way out of datum, not a backup: it cannot be imported back whole.
# Backup and restore are M15's.
class Export::Workspace
  NOTE = "This is your datum workspace as plain files: a way out, not a backup. It cannot be loaded back into datum as it is; use backup and restore for that.".freeze

  def initialize(member)
    raise Access::Denied, "Only owners export the workspace" unless member&.owner? && !member.agent?

    @member = member
    @access = Access.new(member)
  end

  # progress: called now and then while it writes, so a long export shows it is alive.
  def write(path, progress: nil)
    @progress = progress
    Zip::OutputStream.open(path) do |zip|
      @zip = zip
      pages = @access.visible.order(:id).to_a
      folders = pages.to_h { [ it.id, folder_for(it) ] }
      pages.each do |page|
        page.table? ? table(page, folders[page.id]) : page_files(page, folders[page.id], "page")
        @progress&.call
      end
      entry("manifest.json", JSON.pretty_generate(manifest(pages, folders)))
    end
  end

  private
    def entry(name, content = nil)
      @zip.put_next_entry(name)
      if block_given?
        yield @zip
      else
        @zip.write(content)
      end
    end

    def folder_for(page)
      base = page.table? ? "tables" : "pages"
      "#{base}/#{page.id} #{safe_name(page.name)}"
    end

    # A name safe as one part of a path: no separators or control
    # characters, never "." or "..", no leading or trailing dots.
    def safe_name(name, fallback = "Untitled")
      name.to_s.scrub.gsub(%r{[/\\:*?"<>|\u0000-\u001f\u007f]}, " ").squish.gsub(/\A[.\s]+|[.\s]+\z/, "").first(80).presence || fallback
    end

    def manifest(pages, folders)
      children = pages.group_by(&:parent_id)
      node = ->(page) do
        { id: page.id, kind: page.kind, title: page.title, restricted: page.restricted?, folder: folders[page.id],
          children: Array(children[page.id]).sort_by { [ it.position, it.id ] }.map { node.(it) } }
      end
      roots = pages.select { it.parent_id.nil? || !folders.key?(it.parent_id) }.sort_by { [ it.position, it.id ] }
      { datum_version: Datum::VERSION, exported_at: Time.current.utc.iso8601, note: NOTE,
        members: Member.includes(:owner).order(:id).map { { name: it.label, role: it.role, kind: it.kind, active: it.active? } },
        tree: roots.map { node.(it) } }
    end

    # A body as page.html and page.md, its files beside them.
    def page_files(page, folder, name)
      rich_text = page.rich_text_body
      return if name != "page" && rich_text&.body.blank?

      html = body_html(rich_text, "#{folder}/files")
      entry("#{folder}/#{name}.html", document(page.name, html))
      entry("#{folder}/#{name}.md", "# #{page.name}\n\n#{Export::Markdown.from_html(html)}")
    end

    def document(title, html)
      <<~HTML
        <!DOCTYPE html>
        <html lang="en">
        <head><meta charset="utf-8"><title>#{ERB::Util.html_escape(title)}</title></head>
        <body>
        <h1>#{ERB::Util.html_escape(title)}</h1>
        #{html}
        </body>
        </html>
      HTML
    end

    # The body's HTML, sanitised, with each file written to files_folder and
    # linked by name, a mention as @name and an embedded view as its name.
    def body_html(rich_text, files_folder)
      content = rich_text&.body
      return "" if content.blank?

      names = Set.new
      html = content.render_attachments do |attachment|
        case (attachable = attachment.attachable)
        when ActiveStorage::Blob
          name = unique(names, attachable.filename.to_s)
          entry("#{files_folder}/#{name}") { |zip| attachable.download { zip.write(it) } }
          src = ERB::Util.html_escape("files/#{name}")
          attachable.image? ? %(<img src="#{src}" alt="#{ERB::Util.html_escape(name)}">) : %(<a href="#{src}">#{ERB::Util.html_escape(name)}</a>)
        when Member then ERB::Util.html_escape("@#{attachable.name}")
        when View then ERB::Util.html_escape("[View: #{attachable.table&.name} · #{attachable.name}]")
        else ""
        end
      end.fragment.to_html
      Rails::HTML5::SafeListSanitizer.new.sanitize(html)
    end

    # A name not yet in names for this folder, " 2", " 3" added before its
    # extension. Names are compared as a Mac's or Windows's disk compares
    # them: ignoring capitals and Unicode form (#137: café.png composed and
    # decomposed would land on one file).
    def unique(names, name)
      name = safe_name(name, "file")
      candidate = name
      number = 1
      candidate = "#{File.basename(name, ".*")} #{number += 1}#{File.extname(name)}" while names.include?(name_key(candidate))
      names << name_key(candidate)
      candidate
    end

    def name_key(name)
      name.unicode_normalize(:nfc).downcase(:fold)
    rescue ArgumentError, Encoding::CompatibilityError
      name.downcase
    end

    def table(table, folder)
      fields = table.fields.to_a
      entry("#{folder}/rows.csv") { |zip| rows_csv(table, fields) { zip.write(it) } }
      entry("#{folder}/table.json", JSON.pretty_generate(definition(table, fields)))
      notes = table.rich_text_body
      if notes&.body.present?
        html = body_html(notes, "#{folder}/files")
        entry("#{folder}/notes.html", document(table.name, html))
        entry("#{folder}/notes.md", "# #{table.name}\n\n#{Export::Markdown.from_html(html)}")
      end
      table.live_rows.includes(:rich_text_body, files_attachments: :blob).find_each do |row|
        row_files(row, "#{folder}/files/#{row.id}")
        page_files(row, "#{folder}/rows/#{row.id}", "row") if row.rich_text_body&.body.present?
      end
    end

    def rows_csv(table, fields)
      yield Export::Csv::BOM + Export::Csv.line([ "Row id", *fields.map(&:name) ])
      # The order first: in_batches goes by id whatever order it is given.
      table.live_rows.order(:position, :id).pluck(:id).each_slice(Export::View::BLOCK) do |ids|
        rows = Page.where(id: ids).in_order_of(:id, ids).to_a
        reading = Computed::Reading.new(table, fields, rows, @access, shown: Computed::Reading::ALL)
        rows.each { |row| yield Export::Csv.line([ row.id, *fields.map { reading.export_text(it, row) } ]) }
      end
    end

    def row_files(row, folder)
      names = Set.new
      row.files_attachments.each do |attachment|
        blob = attachment.blob
        entry("#{folder}/#{unique(names, blob.filename.to_s)}") { |zip| blob.download { zip.write(it) } }
      end
    end

    def definition(table, fields)
      links = fields.select(&:link?).to_h do |field|
        [ field.key, Link.where(field_id: field.id).order(:from_id, :position).pluck(:from_id, :to_id)
          .group_by(&:first).transform_values { it.map(&:last) } ]
      end
      { id: table.id, title: table.title,
        fields: fields.map { |field| field_definition(field) },
        views: table.views.map(&:as_json),
        links: links }
    end

    def field_definition(field)
      json = { key: field.key, name: field.name, type: field.type, primary: field.primary?, position: field.position, options: field.value_type.public_options }
      return json unless field.type == "formula"

      json.merge(formula: { canonical: field.options["formula"], display: field.value_type.display })
    end
end
