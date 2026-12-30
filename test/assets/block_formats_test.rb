require "test_helper"

# block_formats.js puts the selection back after a format changes whole lines,
# until Lexxy does (#214). When this fails, Lexxy has changed: if it puts the
# selection back itself, take block_formats.js out, with its import and its pin,
# and keep test/system/block_formats_test.rb; else bring this up to date.
class BlockFormatsTest < ActiveSupport::TestCase
  LEXXY = Lexxy::Engine.root.join("app/assets/javascript/lexxy.js").read

  test "Lexxy selects the whole lines and leaves them selected" do
    assert_includes LEXXY, <<-JS
  Gl(Wl(
    rc(Pl(innerStart, "next")),
    oc(
      rc(Pl(innerEnd, "previous")),
      "next",
    ),
  ));
}
    JS
    assert_includes LEXXY, <<-JS
  applyParagraphFormat() {
    const selection = Qr();
    if (!Fr(selection)) return

    $expandSelectionToLineBreaksAndSplitAtEdges(selection, (node) => Nt$2(node));
    H$6(selection, () => eo(), $copyBlockFormat);
  }

  applyHeadingFormat(tag) {
    const selection = Qr();
    if (!Fr(selection)) return

    $expandSelectionToLineBreaksAndSplitAtEdges(selection);
    H$6(selection, () => Jt$2(tag), $copyBlockFormat);
  }

  applyUnorderedListFormat() {
    this.#applyListFormat("bullet", Ee$2);
  }

  applyOrderedListFormat() {
    this.#applyListFormat("number", Oe$1);
  }
    JS
    assert_includes LEXXY, <<-JS
      this.#splitListsAroundSelectedItems(selection);
      $expandSelectionToLineBreaksAndSplitAtEdges(selection);
      const elements = this.#topLevelElementsInSelection(selection);
      if (elements.length === 0) return

      const blockquote = St$1();
      elements[0].insertBefore(blockquote);
      elements.forEach((element) => blockquote.append(element));
    }
  }
    JS
  end
end
