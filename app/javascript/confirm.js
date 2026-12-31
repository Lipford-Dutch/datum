import { element } from "grid/menu"

// Asks before doing something that cannot be undone, in datum's own dialog
// rather than the browser's (a desktop shell may draw none). Answers a
// promise of whether the member said yes; Escape and Cancel say no, and
// Cancel has the focus. The first question of text is the title.
//
// opened is given the open dialog's say(text), to change what is said under
// the question, and answer("yes"), to answer it when it need not be asked.
// answered is told yes or no as the dialog closes, before the promise is.
//
//   if (!await confirm("Clear 1,200 cells?", { action: "Clear" })) return
let count = 0

// The press that answers a question answers it and nothing else. The dialog is
// gone at the first click, so for QUIET ms after it every press on the page is
// ignored: the rest of a double click or a double tap, wherever it lands, and
// Enter or Space held or pressed again. Text can be typed at once: other keys
// work, and a text field takes its spaces and the press that puts the cursor
// in it (inText).
//
// A press is taken or ignored as it begins, and all of it goes the same way,
// wherever it is let go: the page never hears half of one. While one that is
// ignored is held the time stands still, and it starts again when it ends.
//
// It is kept on the window, so it goes on when Turbo changes the page. A
// script's click is not a press. The page says data-answered meanwhile.
const QUIET = 500 // ms, as long as systems take two clicks for one double click
const ENDS = [ "pointerup", "mouseup", "touchend", "pointercancel", "touchcancel", "keyup" ]
const PRESSES = [ "pointerdown", "mousedown", "touchstart", "click", "dblclick", "auxclick", "contextmenu", "keydown", "keypress", ...ENDS ]
const PLAIN = [ "text", "email", "url", "tel", "password", "textarea" ] // fields where a press only places the cursor
const NEAR = 30 // px a hand moves between two clicks
const taken = new Map() // whether the page takes a press, by its key or its pointer
const held = new Map() // the ignored ones not let go yet, each with its kind: mouse, pen, touch or key
let pointer = null // the last pointer pressed: the mouse's and a touch's own events do not say theirs
let quiet = null
let answeredAt = null

// key: the key that answered, when it is still down. at: where the pointer answered.
function ignorePresses(key, at) {
  answeredAt = at
  document.documentElement.toggleAttribute("data-answered", true)
  PRESSES.forEach(type => window.addEventListener(type, ignore, { capture: true, passive: false }))
  window.addEventListener("blur", letGoOfAll) // a press can end in another window
  clearTimeout(quiet)
  if (key) hold(key)
  else letGo()
}

function hold(id, kind = "key") {
  taken.set(id, false)
  held.set(id, kind)
  clearTimeout(quiet)
}

function letGo(id) {
  held.delete(id)
  if (held.size > 0) return
  clearTimeout(quiet)
  quiet = setTimeout(() => {
    PRESSES.forEach(type => window.removeEventListener(type, ignore, { capture: true }))
    window.removeEventListener("blur", letGoOfAll)
    document.documentElement.removeAttribute("data-answered")
    taken.clear()
    pointer = null
  }, QUIET)
}

function letGoOfAll() {
  held.clear()
  letGo()
}

function ignore(event) {
  if (!event.isTrusted) return
  const { type } = event
  const key = event instanceof KeyboardEvent ? event.key : null
  if (key && key !== "Enter" && key !== " ") return
  if (type === "contextmenu" && event.button !== 2 && !held.has(pointer)) return // asked for with a key
  if (type === "pointerdown") {
    // The first of its kind to be down: one of that kind still held was let go without a word.
    if (event.isPrimary) held.forEach((kind, id) => { if (kind === event.pointerType) letGo(id) })
    pointer = event.pointerId
    begin(pointer, inText(event), { kind: event.pointerType })
    // A new press, somewhere else: what is typed next is not for what had the focus.
    if (!taken.get(pointer) && !(answeredAt && Math.hypot(event.clientX - answeredAt.x, event.clientY - answeredAt.y) <= NEAR)) document.activeElement?.blur()
  } else if (type === "keydown" && !(event.repeat && taken.has(key))) {
    begin(key, key === " " && inText(event), { silent: event.metaKey })
  }
  const id = key ?? (type.startsWith("pointer") || taken.has(event.pointerId) ? event.pointerId : pointer) // a click may say its own
  // One that began before the answer still ends.
  if (taken.get(id) ?? ENDS.includes(type)) return
  if ([ "keyup", "pointerup", "pointercancel" ].includes(type)) letGo(id)
  if (event.cancelable && type !== "touchstart") event.preventDefault() // a touch may still scroll
  event.stopImmediatePropagation()
}

// A Mac does not say when a key pressed with Command is let go.
function begin(id, takes, { kind, silent = false } = {}) {
  if (held.has(id)) letGo(id) // its last release never arrived
  if (takes || silent) taken.set(id, takes)
  else hold(id, kind)
}

// Only these take text at once; every other control waits, a new kind too. A
// search field has a button of its own to clear it and a field with a list
// opens it, so they take spaces but no presses. The grid's active cell is
// contenteditable as well, but nobody is editing it yet.
function inText(event) {
  const target = event.composedPath()[0]
  if (target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement) {
    if (event instanceof KeyboardEvent) return PLAIN.includes(target.type) || target.type === "search"
    return PLAIN.includes(target.type) && !target.matches("[list], [role=combobox]")
  }
  return target instanceof HTMLElement && target.isContentEditable && Boolean(target.closest("lexxy-editor")) &&
    !target.closest("a, button, [role=button], [role=checkbox]")
}

// A click on an answer takes the cursor out of a field or an editor. The browser
// gives the focus back to it, but not the cursor, and typing would go nowhere.
// A date keeps its place by itself. An e-mail field does not say where its
// cursor was, but has it again when it gets the focus anew.
function cursorNow() {
  const field = document.activeElement
  if (field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement) {
    const { selectionStart, selectionEnd, selectionDirection } = field
    return () => {
      if (document.activeElement !== field) return
      if (selectionStart !== null) return field.setSelectionRange(selectionStart, selectionEnd, selectionDirection)
      if (field.type !== "email") return
      field.blur()
      field.focus({ preventScroll: true })
    }
  }
  const { anchorNode, anchorOffset, focusNode, focusOffset } = getSelection()
  return () => {
    const editor = document.activeElement
    if (!anchorNode || !editor?.isContentEditable || !editor.contains(anchorNode) || !editor.contains(focusNode)) return
    getSelection().setBaseAndExtent(anchorNode, anchorOffset, focusNode, focusOffset)
  }
}

export function confirm(text, { action = "Continue", danger = true, opened = null, answered = null } = {}) {
  const end = text.indexOf("? ")
  const question = end < 0 ? text : text.slice(0, end + 1)
  const rest = end < 0 ? "" : text.slice(end + 2).trim()
  const id = `confirm-${++count}`
  const dialog = element("dialog", { className: "dialog dialog--confirm", "aria-labelledby": `${id}-title`, "aria-describedby": rest ? `${id}-text` : null },
    element("h1", { id: `${id}-title`, className: "dialog__title", text: question }),
    rest && element("p", { id: `${id}-text`, className: "dialog__text", "aria-live": "polite", text: rest }),
    element("form", { method: "dialog", className: "dialog__actions" },
      element("button", { className: "button", value: "", autofocus: true, text: "Cancel" }),
      element("button", { className: `button ${danger ? "button--danger" : "button--primary"}`, value: "yes", text: action })))
  document.body.append(dialog)
  const back = cursorNow()
  return new Promise(resolve => {
    // Turbo would send the form itself; it only closes the dialog.
    dialog.querySelector("form").dataset.turbo = "false"
    // Answered as soon as the dialog closes. The browser's own "close" event
    // comes a moment later, and what the member does in between is new.
    let open = true
    const close = value => {
      if (!open) return
      open = false
      dialog.close(value)
      dialog.remove()
      back()
      answered?.(value === "yes")
      resolve(value === "yes")
    }
    let down = null // Enter answers as it goes down, Space as it comes up
    let at = null
    dialog.addEventListener("keydown", event => { if (event.key === "Enter") down = event.metaKey ? null : "Enter" })
    dialog.addEventListener("keyup", event => { if (event.key === "Enter") down = null })
    dialog.addEventListener("click", event => { at = event.detail > 0 ? { x: event.clientX, y: event.clientY } : null })
    dialog.addEventListener("submit", event => {
      event.preventDefault()
      ignorePresses(down, at)
      close(event.submitter?.value)
    })
    dialog.addEventListener("cancel", event => {
      event.preventDefault()
      close()
    })
    dialog.addEventListener("close", () => close(dialog.returnValue))
    dialog.showModal()
    opened?.({
      say: words => { 
        const said = dialog.querySelector(".dialog__text")
        if (said && said.textContent !== words) said.textContent = words
       },
      answer: close
    })
  })
}

// For Turbo: data-turbo-confirm asks here. The button's own words name the
// action ("Delete"), unless it says others (data-turbo-confirm-label).
export function confirmForTurbo(text, form, submitter) {
  const label = submitter?.dataset.turboConfirmLabel || form?.dataset.turboConfirmLabel || submitter?.textContent?.trim() || submitter?.value
  return confirm(text, { action: label || "Continue", danger: !/button--primary/.test(submitter?.className || "") })
}
