# The keys of a shortcut on the Help sheet (#100): each way to press it, as
# <kbd>s. A key a Mac names differently carries the Mac's name in data-mac,
# and a way a Mac does not have is marked data-not-mac; help_controller.js
# swaps them on a Mac, so without JavaScript the sheet reads as elsewhere.
module ShortcutsHelper
  def shortcut_keys(shortcut)
    safe_join(shortcut.combos.map { |combo| shortcut_combo(combo) }, " ")
  end

  private
    def shortcut_combo(combo)
      keys = combo.parts.map do |_, (shown, on_mac)|
        tag.kbd(shown, class: "kbd", data: { mac: (on_mac if on_mac != shown) })
      end
      tag.span(safe_join(keys, tag.span("+", class: "help-sheet__plus", aria: { hidden: true })), class: "help-sheet__combo", data: { not_mac: (true unless combo.mac?) })
    end
end
