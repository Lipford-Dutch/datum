# Pure-Ruby Markdown-to-HTML converter and HTML sanitizer for agent page body
# writes (v0.2.0). Uses only Ruby stdlib and Rails' built-in HTML5 sanitizer
# (zero new gems).
class Page::Body::Markdown
  ALLOWED_TAGS = %w[
    p br div span h1 h2 h3 h4 h5 h6 strong b em i u s del ins code pre
    blockquote ul ol li a hr table thead tbody tr th td figure figcaption
    action-text-attachment
  ].freeze

  ALLOWED_ATTRIBUTES = %w[
    href title alt sgid content-type content filename filesize width height presentation
  ].freeze

  LINK_SCHEMES = /\A(?:https?:|mailto:)/i

  def self.to_html(markdown)
    new(markdown.to_s).to_html
  end

  def self.sanitize_html(html)
    sanitizer = Rails::HTML5::SafeListSanitizer.new
    sanitizer.sanitize(html.to_s, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES).to_s
  end

  def initialize(text)
    @lines = text.gsub("\r\n", "\n").gsub("\r", "\n").split("\n", -1)
  end

  def to_html
    out = []
    i = 0
    while i < @lines.length
      line = @lines[i]
      if line.strip.empty?
        i += 1
      elsif line.match?(/\A```/)
        i = consume_code_block(i, out)
      elsif (match = line.match(/\A(\#{1,6})\s+(.*)\z/))
        level = match[1].length
        out << "<h#{level}>#{inline(match[2].strip)}</h#{level}>"
        i += 1
      elsif line.match?(/\A(?:---+|___+|\*\*\*+)\s*\z/)
        out << "<hr>"
        i += 1
      elsif line.match?(/\A>\s?/)
        i = consume_blockquote(i, out)
      elsif line.match?(/\A[-*+]\s+/)
        i = consume_list(i, out, ordered: false)
      elsif line.match?(/\A\d+\.\s+/)
        i = consume_list(i, out, ordered: true)
      else
        i = consume_paragraph(i, out)
      end
    end
    out.join("\n")
  end

  private
    def consume_code_block(i, out)
      i += 1
      code = []
      while i < @lines.length && !@lines[i].match?(/\A```\s*\z/)
        code << @lines[i]
        i += 1
      end
      i += 1 if i < @lines.length
      out << "<pre><code>#{escape(code.join("\n"))}</code></pre>"
      i
    end

    def consume_blockquote(i, out)
      quoted = []
      while i < @lines.length && @lines[i].match?(/\A>\s?/)
        quoted << @lines[i].sub(/\A>\s?/, "")
        i += 1
      end
      out << "<blockquote><p>#{quoted.map { inline(it) }.join("<br>")}</p></blockquote>"
      i
    end

    def consume_list(i, out, ordered:)
      pattern = ordered ? /\A\d+\.\s+(.*)\z/ : /\A[-*+]\s+(.*)\z/
      tag = ordered ? "ol" : "ul"
      items = []
      while i < @lines.length && (match = @lines[i].match(pattern))
        items << "<li>#{inline(match[1])}</li>"
        i += 1
      end
      out << "<#{tag}>#{items.join}</#{tag}>"
      i
    end

    def consume_paragraph(i, out)
      para = []
      while i < @lines.length && !@lines[i].strip.empty? && !block_start?(@lines[i])
        para << @lines[i]
        i += 1
      end
      out << "<p>#{para.map { inline(it) }.join("<br>")}</p>"
      i
    end

    def block_start?(line)
      line.match?(/\A(?:```|\#{1,6}\s|>\s?|[-*+]\s+|\d+\.\s+|(?:---+|___+|\*\*\*+)\s*\z)/)
    end

    def inline(text)
      placeholders = []
      escaped = escape(text)
      # Protect inline code first so emphasis/links inside backticks are untouched.
      escaped = escaped.gsub(/`([^`]+)`/) do
        idx = placeholders.length
        placeholders << "<code>#{Regexp.last_match(1)}</code>"
        "\u0001CODE#{idx}\u0001"
      end
      escaped = escaped.gsub(/\[([^\]]+)\]\(([^)\s]+)\)/) do
        label = Regexp.last_match(1)
        url = CGI.unescapeHTML(Regexp.last_match(2))
        if url.match?(LINK_SCHEMES)
          # The address is set aside too, so emphasis never reaches into it (foo_bar_baz); the label keeps it.
          idx = placeholders.length
          placeholders << %(<a href="#{escape(url)}">)
          "\u0001CODE#{idx}\u0001#{label}</a>"
        else
          label
        end
      end
      escaped = escaped.gsub(/\*\*([^*]+)\*\*|__([^_]+)__/) { "<strong>#{Regexp.last_match(1) || Regexp.last_match(2)}</strong>" }
      escaped = escaped.gsub(/~~([^~]+)~~/) { "<del>#{Regexp.last_match(1)}</del>" }
      escaped = escaped.gsub(/(?<!\*)\*([^*]+)\*(?!\*)|(?<!_)_([^_]+)_(?!_)/) { "<em>#{Regexp.last_match(1) || Regexp.last_match(2)}</em>" }
      escaped.gsub(/\u0001CODE(\d+)\u0001/) { placeholders[Regexp.last_match(1).to_i] }
    end

    def escape(text) = ERB::Util.html_escape(text)
end
