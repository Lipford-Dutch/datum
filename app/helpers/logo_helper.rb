# The logo (app/assets/images, docs/DESIGN.md §8), inlined so its colors come
# from tokens.css: the mark in brand, the word in ink. A dark theme then shows
# the on-dark version with no second set of colors.
module LogoHelper
  # The mark alone, beside the wordmark's text: decorative.
  def datum_mark = logo_svg("datum-mark", "logo logo--mark", decorative: true)

  # The mark and the word, named "datum".
  def datum_logo = logo_svg("datum-logo", "logo logo--full", decorative: false)

  private
    # The file's fills become classes, in order: the mark, then the word.
    def logo_svg(name, css, decorative:)
      svg = Rails.root.join("app/assets/images/#{name}.svg").read.strip
      parts = %w[logo__mark logo__word]
      svg = svg.gsub(/ fill="#\h+"/) { %( class="#{parts.shift}") }
      svg = svg.sub(/ width="\d+" height="\d+"/, "").sub("<svg ", %(<svg class="#{css}" ))
      svg = svg.sub(%(role="img" aria-label="datum"), %(aria-hidden="true" focusable="false")) if decorative
      svg.html_safe # our own file, read from the app
    end
end
