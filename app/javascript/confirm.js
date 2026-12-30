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
// Enter or Space held or pressed again. A press begun in that time is ignored
// until it is let go, however long that is, and then the time starts again.
// It is kept on the window, so it goes on when Turbo changes the page. Text
// can be typed at once: other keys work, and a text field takes its spaces and
// the press that puts the cursor in it. A click made by a script works too.
// The page says data-answered meanwhile.
const QUIET = 500 // ms, as long as systems take two clicks for one double click
const PRESSES = [ "pointerdown", "mousedown", "touchstart", "pointerup", "mouseup", "touchend", "pointercancel", "touchcancel",
  "click", "dblclick", "auxclick", "keydown", "keypress", "keyup" ]
const TEXT = "textarea, [contenteditable]:not([contenteditable=false]), " +
  "input:not([type=button], [type=submit], [type=reset], [type=image], [type=file], [type=checkbox], [type=radio], [type=range], [type=color])"
const NEAR = 30 // px a hand moves between two clicks
let quiet = null
let down = false // an ignored press is not let go yet
let answeredAt = null

// held: the key that answered is still down. at: where the pointer answered.
function ignorePresses(held, at) {
  clearTimeout(quiet)
  answeredAt = at
  document.documentElement.toggleAttribute("data-answered", true)
  PRESSES.forEach(type => window.addEventListener(type, ignore, { capture: true, passive: false }))
  window.addEventListener("blur", released) // a press can end in another window
  down = held
  if (!held) released()
}

function released() {
  down = false
  clearTimeout(quiet)
  quiet = setTimeout(() => {
    PRESSES.forEach(type => window.removeEventListener(type, ignore, { capture: true }))
    window.removeEventListener("blur", released)
    document.documentElement.removeAttribute("data-answered")
  }, QUIET)
}

function ignore(event) {
  if (!event.isTrusted) return
  const key = event instanceof KeyboardEvent
  if (key && event.key !== "Enter" && event.key !== " ") return
  const typing = event.key !== "Enter" && inText(event)
  if ([ "keyup", "pointerup", "pointercancel" ].includes(event.type) && (down || !typing)) released()
  if (typing) return
  if (event.cancelable && event.type !== "touchstart") event.preventDefault() // a touch may still scroll
  event.stopImmediatePropagation()
  // A Mac does not say when a key pressed with Command is let go.
  if (event.type === "keydown" && !event.metaKey) pressed()
  if (event.type === "pointerdown" && event.button === 0) {
    pressed()
    // A new press, somewhere else: what is typed next is not for what had the focus.
    if (!answeredAt || Math.hypot(event.clientX - answeredAt.x, event.clientY - answeredAt.y) > NEAR) document.activeElement?.blur()
  }
}

function pressed() {
  down = true
  clearTimeout(quiet)
}

function inText(event) {
  const target = event.composedPath()[0]
  return target instanceof Element && Boolean(target.closest(TEXT)) && !target.closest("button, a, summary, [role=button]")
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
      answered?.(value === "yes")
      resolve(value === "yes")
    }
    let held = false // Enter answers as it goes down, Space as it comes up
    let at = null
    dialog.addEventListener("keydown", event => { if (event.key === "Enter") held = !event.metaKey })
    dialog.addEventListener("keyup", event => { if (event.key === "Enter") held = false })
    dialog.addEventListener("click", event => { at = event.detail > 0 ? { x: event.clientX, y: event.clientY } : null })
    dialog.addEventListener("submit", event => {
      event.preventDefault()
      ignorePresses(held, at)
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
