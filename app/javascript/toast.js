import { element } from "grid/menu"

// A message at the bottom of the window about what was just done, with a
// button to undo it. It goes by itself, but not while the pointer or the
// focus is on it; it never takes the focus. What it offers is always
// elsewhere too (an undo: the trash). The live region that says it aloud is
// in the page from the start (the layout).
const SHOWN_FOR = 10_000

let shown = null

export function toast(text, action = null) {
  dismiss()
  const region = element("section", { className: "toasts", popover: "manual", "aria-label": "Messages" })
  const card = element("div", { className: "toast" }, element("p", { className: "toast__text", text }))
  let timer = null
  const wait = () => { clearTimeout(timer); timer = setTimeout(close, SHOWN_FOR) }
  const close = () => {
    clearTimeout(timer)
    region.remove()
    if (shown === close) shown = null
  }
  if (action) {
    card.append(element("button", { type: "button", className: "button button--quiet toast__action", text: action.label, onclick: () => { close(); action.action() } }))
  }
  card.append(element("button", { type: "button", className: "button button--quiet toast__close", "aria-label": "Dismiss", text: "×", onclick: close }))
  ;[ "pointerenter", "focusin" ].forEach(name => card.addEventListener(name, () => clearTimeout(timer)))
  ;[ "pointerleave", "focusout" ].forEach(name => card.addEventListener(name, () => { if (!card.contains(document.activeElement)) wait() }))
  region.append(card)
  document.body.append(region)
  region.showPopover?.()
  shown = close
  wait()

  const aloud = document.getElementById("toast_status")
  if (aloud) aloud.textContent = action ? `${text} ${action.label} is available.` : text
}

export function dismiss() {
  shown?.()
}
