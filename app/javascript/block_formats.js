import { Lexical } from "lexxy"

// Choosing a heading, Normal, a list or Quote changes whole lines. Lexxy 1.0.4
// selects those lines to do it and leaves them selected, so the next letter
// typed replaced them (#214). Here the cursor, or what was selected before, is
// put back afterwards.
//
// A line that becomes a heading or an item is a new line in the editor, and
// what was in it moves there. So an end of the selection in a text is found
// again by the text, and one beside a mention, say, by what it stood after, or
// before. When either end is not found, as on an empty line, what Lexxy leaves
// selected stays.
//
// Goes when Lexxy puts it back itself: block_formats_test.rb fails then.
const FORMATS = [ "applyHeadingFormat", "applyParagraphFormat", "applyUnorderedListFormat", "applyOrderedListFormat", "toggleBlockquote" ]

// Answers how to put this end of the selection back, or null when it cannot be.
// Lexxy moves the point itself, so all of it is read here.
function remember(point) {
  const { offset, type } = point, node = point.getNode()
  if (type === "text") return () => node.isAttached() && offset <= node.getTextContentSize() ? [ node.getKey(), offset, "text" ] : null
  const before = node.getChildAtIndex(offset - 1), after = node.getChildAtIndex(offset)
  return () => {
    if (before?.isAttached()) return [ before.getParent().getKey(), before.getIndexWithinParent() + 1, "element" ]
    if (after?.isAttached()) return [ after.getParent().getKey(), after.getIndexWithinParent(), "element" ]
    return null
  }
}

// Whether a selection crosses a table's edge, or takes in a whole table. Every
// cell is a top level of its own, so the lines in it are selected beside the
// table they are in. Lexxy's Quote moves them all: it empties the table, or puts
// a cell inside a quote inside that same cell, which freezes the page (#256).
// Goes when Lexxy leaves such lines where they are: block_formats_test.rb fails then.
function crossesTable(selection) {
  const lines = new Set(selection.getNodes().map(node => node.getTopLevelElement()).filter(Boolean))
  return [ ...lines ].some(line => line.getParents().some(parent => lines.has(parent)))
}

// Whether one table is all that is selected, with two cells or more. Lexxy's Code
// block moves the words of the cells into code beside those cells, inside the
// table, where there can be no code: it is dropped, and the words with it. Lexxy
// passes over a line above or below that has nothing in it selected, so such a
// line does not count here. With words beside the table selected too, they all
// become code, and nothing is lost.
// Goes when Lexxy keeps the words: block_formats_test.rb fails then.
function onlyTable(selection) {
  const cells = selection.getNodes().filter(node => node.getType() === "tablecell"), table = cells[0]?.getParent().getParent()
  if (cells.length < 2 || !cells.every(cell => table.isParentOf(cell))) return false
  const beside = [ selection.anchor, selection.focus ].every(point => {
    const node = point.getNode(), block = [ node, ...node.getParents() ].find(each => table.getParent().is(each.getParent()))
    return block && Math.abs(block.getIndexWithinParent() - table.getIndexWithinParent()) <= 1
  })
  const [ selected, words ] = [ selection, table ].map(each => each.getTextContent().replace(/\s/g, ""))
  return beside && selected === words
}

// Whether the selection runs from one cell to another of the same table, as from
// a table in the one to a table in the other. The editor makes most of these a
// selection of cells, which Code block leaves alone; the rest lose their words
// as above.
function cellToCell({ anchor, focus }) {
  const around = anchor.getNode().getParents(), shared = focus.getNode().getParents().find(each => around.some(parent => parent.is(each)))
  return [ "tablerow", "tablecell" ].includes(shared?.getFirstChild()?.getType())
}

// An editor makes its contents anew each time it is put on the page.
document.addEventListener("lexxy:initialize", ({ target: { contents } }) => {
  const toggleCodeBlock = contents.toggleCodeBlock
  contents.toggleCodeBlock = function (...given) {
    const selection = Lexical.$getSelection()
    if (!Lexical.$isRangeSelection(selection) || !(cellToCell(selection) || onlyTable(selection))) toggleCodeBlock.apply(this, given)
  }
  for (const format of FORMATS) {
    const change = contents[format]
    contents[format] = function (...given) {
      const selection = Lexical.$getSelection(), ranged = Lexical.$isRangeSelection(selection)
      if (format === "toggleBlockquote" && ranged && crossesTable(selection)) return
      const ends = ranged ? [ selection.anchor, selection.focus ].map(remember) : []
      const before = selection?.clone()
      change.apply(this, given)
      const [ anchor, focus ] = ends.map(end => end())
      if (!anchor || !focus) return
      before.anchor.set(...anchor)
      before.focus.set(...focus)
      Lexical.$setSelection(before)
    }
  }
})
