# A page body's HTML as Markdown (M13), for the workspace export: headings,
# paragraphs, bold, italic, struck text, code, links, images, lists (nested),
# quotes, rules and line breaks; anything else gives its text. Written here
# for the few elements a body holds rather than adding a gem.
class Export::Markdown
  def self.from_html(html) = new.convert(Nokogiri::HTML5.fragment(html.to_s))

  def convert(node)
    blocks(node).gsub(/\n{3,}/, "\n\n").strip + "\n"
  end

  private
    def blocks(node, depth = 0)
      node.children.map { block(it, depth) }.join
    end

    def block(node, depth)
      return inline(node) if node.text?

      case node.name
      when /\Ah([1-6])\z/ then "\n\n#{"#" * $1.to_i} #{inline_children(node).strip}\n\n"
      when "p", "div" then "\n\n#{inline_children(node).strip}\n\n"
      when "ul", "ol" then "\n\n#{list(node, depth)}\n\n"
      when "blockquote" then "\n\n#{blocks(node, depth).strip.lines.map { "> #{it}" }.join}\n\n"
      when "pre" then "\n\n```\n#{node.text.chomp}\n```\n\n"
      when "hr" then "\n\n---\n\n"
      when "figure" then "\n\n#{inline_children(node).strip}\n\n"
      else inline(node)
      end
    end

    def list(node, depth)
      ordered = node.name == "ol"
      node.element_children.select { it.name == "li" }.each_with_index.map do |item, index|
        marker = ordered ? "#{index + 1}." : "-"
        nested = item.element_children.select { it.name.in?(%w[ul ol]) }
        text = item.children.reject { nested.include?(it) }.map { inline(it) }.join.strip
        line = "#{"  " * depth}#{marker} #{text}"
        ([ line ] + nested.map { list(it, depth + 1) }).join("\n")
      end.join("\n")
    end

    def inline_children(node) = node.children.map { inline(it) }.join

    def inline(node)
      return escape(node.text.gsub(/\s+/, " ")) if node.text?
      return "" unless node.element?

      text = inline_children(node)
      case node.name
      when "strong", "b" then text.strip.empty? ? text : "**#{text.strip}**"
      when "em", "i" then text.strip.empty? ? text : "*#{text.strip}*"
      when "s", "del", "strike" then "~~#{text.strip}~~"
      when "code" then "`#{node.text}`"
      when "br" then "  \n"
      when "a" then "[#{text.strip}](#{node["href"]})"
      when "img" then "![#{escape(node["alt"].to_s)}](#{node["src"]})"
      when "ul", "ol", "p", "div", "blockquote", "pre", "hr", /\Ah[1-6]\z/ then block(node, 0)
      else text
      end
    end

    def escape(text) = text.gsub(/([\\`*_\[\]])/) { "\\#{$1}" }
end
