# Drawing a page body with its embedded views live. Action Text renders the
# body and then sanitises it, which would strip a live view's markup (its
# grid, its form); so each embed goes through the sanitiser as its bare
# reference, and is drawn afterwards from our own partial, for whoever is
# looking: Access decides what it shows (Embeds.state). The reference itself
# (the signed id) is not sent back. An embed is found by what Action Text
# drew for it (the card View renders, so its sgid resolved to a view), or by
# its stored content type (a view deleted since); either way the reference
# is resolved again, and anything but a view draws the placeholder.
module EmbedsHelper
  PUBLIC_ROWS = 20 # rows an embed shows through a public link
  CARD = "embed-card" # the class of the card View's partial draws (embeds/_card)

  def render_body_with_embeds(content)
    html = render_action_text_content(content)
    return html unless html.include?(Embeds::CONTENT_TYPE) || html.include?(CARD)

    fragment = Nokogiri::HTML5.fragment(html)
    embeds = fragment.css(ActionText::Attachment.tag_name).select do |node|
      node["content-type"] == Embeds::CONTENT_TYPE || node.element_children.any? { it["class"].to_s.split.include?(CARD) }
    end
    drawn = embeds.each_with_index.map do |node, index|
      view = Embeds.locate(node["sgid"])
      node.replace(Nokogiri::XML::Comment.new(fragment.document, "datum-embed-#{index}"))
      render("embeds/embed", view: view, index: index)
    end
    fragment.to_html.gsub(/<!--datum-embed-(\d+)-->/) { drawn[$1.to_i] }.html_safe
  end

  # Who is looking: the request's own Access (a member's, or a public link's).
  def embed_access
    respond_to?(:access) ? access : Access.new(Current.member)
  end

  # The first rows of view through a public link, or nil when the view
  # filters or sorts by a field the link may not use (M6: one derived from
  # a table it does not reach), so the embed shows its placeholder.
  def public_embed_rows(view)
    Rows::Query.new(view.table, member: nil, access: embed_access, filters: view.filters, sorts: view.sorts, limit: PUBLIC_ROWS).result
  rescue Rows::Query::Invalid
    nil
  end

  # The members a person field can name, for every grid on the page.
  def embed_members
    @embed_members ||= Member.includes(:owner).order(:name).map { { id: it.id, name: it.label, active: it.active? } }
  end
end
