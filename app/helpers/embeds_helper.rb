# Drawing a page body with its embedded views live. Action Text renders the
# body and then sanitises it, which would strip a live view's markup (its
# grid, its form); so each embed goes through the sanitiser as its bare
# reference, and is drawn afterwards from our own partial, for whoever is
# looking: Access decides what it shows (Embeds.state). The reference itself
# (the signed id) is not sent back.
module EmbedsHelper
  PUBLIC_ROWS = 20 # rows an embed shows through a public link
  EMBED_SELECTOR = "#{ActionText::Attachment.tag_name}[content-type='#{Embeds::CONTENT_TYPE}']".freeze

  def render_body_with_embeds(content)
    html = render_action_text_content(content)
    return html unless html.include?(Embeds::CONTENT_TYPE)

    fragment = Nokogiri::HTML5.fragment(html)
    drawn = fragment.css(EMBED_SELECTOR).each_with_index.map do |node, index|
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

  # The members a person field can name, for every grid on the page.
  def embed_members
    @embed_members ||= Member.order(:name).map { { id: it.id, name: it.name, active: it.active? } }
  end
end
