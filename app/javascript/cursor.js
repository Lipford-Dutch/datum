// The browser moves the cursor in an editor by itself, for an arrow key or a
// click, and tells the editor a moment later (selectionchange). On a busy page
// the keys pressed meanwhile come first, and the editor takes them where the
// cursor was: with a word selected, Right and then Enter or Backspace lost the
// word. So when the cursor has moved and the editor has not heard, it is told
// before the next key. That only makes the editor read the selection the browser
// already has; it moves nothing. While an input method composes a word, the keys
// are its own and nothing is done.

const MOVES = new Set([ "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown" ])

let before = null // where the cursor was, until the browser tells that it moved

const place = () => {
  const { anchorNode, anchorOffset, focusNode, focusOffset } = getSelection()
  return [ anchorNode, anchorOffset, focusNode, focusOffset ]
}

const inEditor = event => event.target.closest?.("lexxy-editor")

document.addEventListener("selectionchange", () => { before = null })

document.addEventListener("mousedown", event => {
  if (inEditor(event)) before ??= place()
}, true)

// Before the editor's own listener, which is on its text.
document.addEventListener("keydown", event => {
  if (event.isComposing || !inEditor(event)) return
  if (before && place().some((part, index) => part !== before[index])) document.dispatchEvent(new Event("selectionchange"))
  before = null
  // With Control or Command a letter can move it too, such as Control-E on a Mac.
  if (MOVES.has(event.key) || event.ctrlKey || event.metaKey) before = place()
}, true)
