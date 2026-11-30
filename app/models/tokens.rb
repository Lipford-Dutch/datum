# The colors in tokens.css, for what cannot read a CSS variable: the web app
# manifest, the theme-color tags and the icons (bin/icons). tokens.css stays
# the one place a color is written.
module Tokens
  PATH = File.expand_path("../assets/stylesheets/tokens.css", __dir__)
  BLOCKS = { light: /^:root, \[data-theme="light"\] \{(.*?)\}/m, dark: /^\[data-theme="dark"\] \{(.*?)\}/m }.freeze

  # The hex value of a color token ("brand") in a theme (:light or :dark).
  def self.color(name, theme = :light)
    colors(theme).fetch(name.to_s) { raise KeyError, "tokens.css has no --#{name} for #{theme}" }
  end

  def self.colors(theme)
    @colors ||= {}
    @colors[theme] ||= begin
      block = File.read(PATH)[BLOCKS.fetch(theme), 1] or raise KeyError, "tokens.css has no #{theme} block"
      block.scan(/--([\w-]+):\s*(#\h+)/).to_h
    end
  end
end
