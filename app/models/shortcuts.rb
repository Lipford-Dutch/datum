# The keyboard shortcuts of config/shortcuts.yml (#100), read once: what the
# Help sheet shows and, line for line, what docs/guide/shortcuts.md lists.
module Shortcuts
  FILE = Rails.root.join("config/shortcuts.yml")

  # Each key name the file may use: [ shown elsewhere, shown on a Mac, its
  # name in the guide's markdown (pymdownx.keys) ].
  KEYS = {
    "Mod" => [ "Ctrl", "Cmd", "ctrl" ], "Ctrl" => [ "Ctrl", "Ctrl", "ctrl" ],
    "Alt" => [ "Alt", "Option", "alt" ], "Shift" => [ "Shift", "Shift", "shift" ],
    "Up" => [ "↑", "↑", "up" ], "Down" => [ "↓", "↓", "down" ],
    "Left" => [ "←", "←", "left" ], "Right" => [ "→", "→", "right" ],
    "PageUp" => [ "Page Up", "Page Up", "page-up" ], "PageDown" => [ "Page Down", "Page Down", "page-down" ],
    "Home" => [ "Home", "Home", "home" ], "End" => [ "End", "End", "end" ],
    "Tab" => [ "Tab", "Tab", "tab" ], "Enter" => [ "Enter", "Return", "enter" ],
    "Escape" => [ "Esc", "Esc", "escape" ], "Space" => [ "Space", "Space", "space" ],
    "Delete" => [ "Delete", "Delete", "delete" ], "Backspace" => [ "Backspace", "Backspace", "backspace" ],
    "ContextMenu" => [ "Menu key", "Menu key", "context-menu" ],
    "F2" => [ "F2", "F2", "f2" ], "F10" => [ "F10", "F10", "f10" ],
    "/" => [ "/", "/", "slash" ], "?" => [ "?", "?", %("?") ],
    "Click" => [ "click", "click", %("click") ]
  }.merge(("A".."Z").to_h { [ it, [ it, it, it.downcase ] ] }).freeze

  # One way to press a shortcut, such as "Mod+Shift+Z".
  class Combo
    MAC_WRITTEN = { "Mod" => "cmd", "Alt" => "option" }.freeze # how the guide names them on a Mac

    attr_reader :keys

    def initialize(keys, mac: true)
      @keys = keys
      @mac = mac
    end

    def mac? = @mac

    def parts = keys.split("+").map { |name| [ name, KEYS.fetch(name) { raise ArgumentError, "#{name} is not a key Shortcuts knows" } ] }

    # As the guide writes it, Ctrl for Mod; with mac: true, as on a Mac.
    def markdown(mac: false) = "++#{parts.map { |name, (_, _, written)| (mac && MAC_WRITTEN[name]) || written }.join("+")}++"
  end

  Shortcut = Data.define(:combos, :does) do
    # A line of the guide's table: the keys, then the Mac's where they differ.
    def markdown
      plain = combos.map(&:markdown).join(" ")
      mac = combos.select(&:mac?).map { it.markdown(mac: true) }.join(" ")
      "| #{plain}#{" (on a Mac: #{mac})" unless mac == plain} | #{does} |"
    end
  end

  Group = Data.define(:name, :shortcuts)

  class << self
    def groups
      @groups ||= YAML.load_file(FILE).map do |group|
        shortcuts = group.fetch("shortcuts").map do |shortcut|
          combos = shortcut.fetch("keys").map { it.is_a?(Hash) ? Combo.new(it.fetch("keys"), mac: it.fetch("mac", true)) : Combo.new(it) }
          combos.each(&:parts) # an unknown key name fails here, not on a page
          Shortcut.new(combos: combos, does: shortcut.fetch("does"))
        end
        Group.new(name: group.fetch("group"), shortcuts: shortcuts)
      end.freeze
    end
  end
end
