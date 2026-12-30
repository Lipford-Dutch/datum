require "test_helper"

# block_formats.js puts the selection back after a format changes whole lines,
# until Lexxy does (#214). When this fails, Lexxy has changed.
class BlockFormatsTest < ActiveSupport::TestCase
  LEXXY = Lexxy::Engine.root.join("app/assets/javascript/lexxy.js").read

  WHAT_TO_DO = "If Lexxy now puts the selection back itself, take block_formats.js out, with its import and its pin, " \
    "and keep test/system/block_formats_test.rb. If not, bring this test up to date."

  test "Lexxy selects the whole lines and leaves them selected" do
    assert_unchanged "$expandSelectionToLineBreaksAndSplitAtEdges", <<-JS
  Gl(Wl(
    rc(Pl(innerStart, "next")),
    oc(
      rc(Pl(innerEnd, "previous")),
      "next",
    ),
  ));
}
    JS
    assert_unchanged "applyParagraphFormat, applyHeadingFormat or a list format", <<-JS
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
    assert_unchanged "toggleBlockquote", <<-JS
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

  private
    # Not assert_includes, which prints all of Lexxy.
    def assert_unchanged(name, source)
      assert LEXXY.include?(source), "#{name} changed in lexxy.js. #{WHAT_TO_DO}"
    end
end
