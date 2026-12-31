require "test_helper"

# block_formats.js puts the selection back after a format changes whole lines,
# until Lexxy does (#214). It also keeps Quote from a selection that crosses a
# table's edge, and Code block from a table alone, until Lexxy can take them
# (#256). When this fails, Lexxy has changed.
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

  test "Lexxy's Quote moves the lines in a table's cells along with the table" do
    if_fixed = "If Lexxy's Quote now takes a table whole, without a freeze, take crossesTable out of block_formats.js, " \
      "and have the tests of a table's edge in test/system/block_formats_test.rb expect the quote. If not, bring this test up to date."
    assert_unchanged "toggleBlockquote", <<-JS, if_fixed
    const topLevelElements = this.#topLevelElementsInSelection(selection);

    const allQuoted = topLevelElements.length > 0 && topLevelElements.every(Mt$2);

    if (allQuoted) {
      topLevelElements.forEach(node => this.#unwrap(node));
    } else {
      topLevelElements.filter(Mt$2).forEach(node => this.#unwrap(node));

      this.#splitListsAroundSelectedItems(selection);
      $expandSelectionToLineBreaksAndSplitAtEdges(selection);
      const elements = this.#topLevelElementsInSelection(selection);
    JS
    assert_unchanged "#topLevelElementsInSelection", <<-JS, if_fixed
  #topLevelElementsInSelection(selection) {
    const elements = new Set();
    for (const node of selection.getNodes()) {
      const topLevel = node.getTopLevelElement();
      if (topLevel) elements.add(topLevel);
    }
    return Array.from(elements)
  }
    JS
  end

  test "Lexxy's Code block puts the code beside the last thing selected, also inside a table" do
    if_fixed = "If Lexxy's Code block now keeps the words of a table that is all that is selected, take onlyTable and cellToCell out of block_formats.js, " \
      "and have its tests in test/system/block_formats_test.rb expect the code. If not, bring this test up to date."
    assert_unchanged "toggleCodeBlock", <<-JS, if_fixed
      $expandSelectionToLineBreaksAndSplitAtEdges(selection);
      for (const blocks of this.#blockLevelElementRunsInSelection(selection)) {
        this.#convertToCodeBlock(this.#outermostElements(blocks));
      }
    }
  }

  #convertToCodeBlock(elements) {
    const codeNode = I$1("plain");
    elements.at(-1).insertAfter(codeNode);
    codeNode.selectEnd();
    this.insertAtCursor(...elements);
  }
    JS
    assert_unchanged "#blockLevelElementRunsInSelection", <<-JS, if_fixed
    for (const node of selection.getNodes()) {
      const block = dl(node, (parent) => Wi(parent) && !parent.isInline());
      if (block) {
        runs.at(-1).add(block);
    JS
  end

  private
    # Not assert_includes, which prints all of Lexxy.
    def assert_unchanged(name, source, what_to_do = WHAT_TO_DO)
      assert LEXXY.include?(source), "#{name} changed in lexxy.js. #{what_to_do}"
    end
end
