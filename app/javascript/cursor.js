// The browser moves the cursor in an editor by itself, for an arrow key or a
// click, and tells the editor a moment later (selectionchange). On a busy page
// the keys pressed meanwhile come first, and the editor takes them where the
// cursor was: with a word selected, Right and then Enter or Backspace lost the
// word. So when the cursor has moved and the editor has not heard, it is told
// before the next key, or before the mouse is pressed on its toolbar. That only
// makes the editor read the selection the browser already has; it moves nothing.
// While an input method composes a word, the keys are its own and nothing is
// done.

const MOVES = new Set([ "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown" ])

// After a click, or a key that may move the cursor: the editor it was in, and
// where that editor last heard the cursor was. While the mouse button is down
// each move of a drag is told, and more may come, also after a key. It ends when
// the browser has told the rest, at the next key once the button is up, or when
// the focus leaves the editor, which it also does when the page goes to the
// background.
let watch = null

const place = () => {
  const { anchorNode, anchorOffset, focusNode, focusOffset } = getSelection()
  return [ anchorNode, anchorOffset, focusNode, focusOffset ]
}

const editorOf = event => event.target.closest?.("lexxy-editor")

// The cursor moved within this editor, and the editor has not heard.
function behind(editor) {
  if (watch?.editor !== editor) return false
  const now = place()
  return now.some((part, index) => part !== watch.at[index]) && editor.contains(now[0]) && editor.contains(now[2])
}

document.addEventListener("selectionchange", () => {
  if (watch?.dragging) watch.at = place()
  else watch = null
})

document.addEventListener("mousedown", event => {
  const editor = editorOf(event)
  // A press on the text moves the cursor itself; one on the toolbar uses it.
  if (editor && !event.target.isContentEditable && behind(editor)) document.dispatchEvent(new Event("selectionchange"))
  if (!editor) watch = null
  else if (watch?.editor === editor) watch.dragging = true
  else watch = { editor, at: place(), dragging: true }
}, true)

document.addEventListener("mouseup", () => { if (watch) watch.dragging = false }, true)

document.addEventListener("focusout", event => {
  if (!watch?.editor.contains(event.relatedTarget)) watch = null
})

// Before the editor's own listener, which is on its text.
document.addEventListener("keydown", event => {
  const editor = editorOf(event)
  if (event.isComposing || !editor) return
  if (behind(editor)) document.dispatchEvent(new Event("selectionchange"))
  // With Control or Command a letter can move it too, such as Control-E on a Mac.
  const moves = MOVES.has(event.key) || event.ctrlKey || event.metaKey
  // A key pressed during a drag, such as Shift, does not end it.
  const dragging = watch?.editor === editor && watch.dragging
  watch = moves || dragging ? { editor, at: place(), dragging } : null
}, true)
