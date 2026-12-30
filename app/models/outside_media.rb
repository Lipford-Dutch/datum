# Pictures, video and sound in a stored text (a page's body, a comment) that
# are on another site. datum keeps only files uploaded to it, so reading a
# page never loads one: a sentence stands in its place, and the text around
# it and what is stored stay as they were.
module OutsideMedia
  PICTURE = "A picture from another site is not shown here."
  OTHER = "Something from another site is not shown here."
  ADDRESSES = %w[ src srcset data ].freeze
  CONTAINERS = %w[ picture video audio object ].freeze
  MEDIA = "img, video, audio, source, track, embed, object, iframe, picture".freeze
  # Whether html may hold anything to look at, before it is parsed.
  MAY_HOLD = /<(?:img|video|audio|source|track|embed|object|iframe|picture)\b|\s(?:style|background|url|content)=/i

  module_function

  # fragment with each one replaced. here: datum's own address, as in "https://datum.example".
  def hide(fragment, here: nil)
    # The outermost of each: a video goes with the sources inside it.
    fragment.css(MEDIA).map { outermost(it) }.uniq.each do |node|
      stand_in(node) if [ node, *node.css("*") ].any? { |each| ADDRESSES.any? { outside?(each[it], here) } }
    end
    fragment.css("[poster], [background]").each { |node| %w[ poster background ].each { |name| node.remove_attribute(name) if outside?(node[name], here) } }
    fragment.css("[url]").each { it.remove_attribute("url") if outside?(it["url"], here) } # an attachment's tag, once drawn, needs none
    fragment.css("[content]").each { it.remove_attribute("content") }
    # The sanitiser lets no address into a style; one that came through goes with it.
    fragment.css("[style]").each { it.remove_attribute("style") if it["style"].match?(BodyMarkup::FETCHES) }
    fragment
  end

  def outermost(node)
    node = node.parent while node.parent&.element? && node.parent.name.in?(CONTAINERS)
    node
  end

  def stand_in(node)
    sentence = node.name.in?(%w[ img picture ]) ? PICTURE : OTHER
    span = Nokogiri::XML::Node.new("span", node.document)
    span["class"] = "embed__placeholder"
    span.content = sentence
    node.replace(span)
  end

  # Only a path on this site, datum's own address, or a picture written out in
  # the text itself is not outside. Anything a browser could read otherwise is.
  def outside?(address, here)
    return false if address.nil?

    address = address.strip
    return false if address.empty? || address.match?(%r{\Adata:image/(?!svg)}i)
    return true if address.match?(/[\\[:cntrl:]]/)

    !(address.match?(%r{\A/(?!/)}) || (here && address.start_with?("#{here}/")))
  end
end
