import { isPhone } from "phone"

// Menus and small panels that open from the grid: a header's or a row's
// menu, adding a field, the filter, sort and group panels. One is open at a
// time. A menu follows the ARIA menu pattern (arrows, Home, End, Enter,
// Escape); a panel keeps Tab inside it. Closing returns focus where it was.
let open = null

export function closePopup() {
  open?.close()
}

// On a phone a menu or panel is a sheet along the bottom of the screen
// (M14), within reach of a thumb; elsewhere it opens by its anchor.
function place(element, anchor, point) {
  document.body.append(element)
  const sheet = isPhone()
  element.classList.toggle("popup--sheet", sheet)
  if (sheet) return Object.assign(element.style, { left: "", top: "" })
  const rect = point ? { left: point.x, bottom: point.y, top: point.y } : anchor.getBoundingClientRect()
  const width = element.offsetWidth
  const left = Math.max(8, Math.min(rect.left, window.innerWidth - width - 8))
  const below = rect.bottom + 4
  const top = below + element.offsetHeight > window.innerHeight - 8 ? Math.max(8, rect.top - element.offsetHeight - 4) : below
  Object.assign(element.style, { left: `${left + window.scrollX}px`, top: `${top + window.scrollY}px` })
}

// returnTo: the element to focus after, or a function that finds it (one
// drawn again while the panel was open).
function track(element, returnTo, onClose) {
  closePopup()
  const outside = event => {
    if (!element.contains(event.target)) popup.close({ refocus: false })
  }
  const popup = {
    element,
    close({ refocus = true } = {}) {
      if (open !== popup) return
      open = null
      document.removeEventListener("pointerdown", outside, true)
      element.remove()
      onClose?.()
      const back = typeof returnTo === "function" ? returnTo() : returnTo
      if (refocus && back?.isConnected) back.focus()
    }
  }
  open = popup
  setTimeout(() => document.addEventListener("pointerdown", outside, true))
  return popup
}

// items: [{ label, action, href, newTab, danger }] or "-" for a divider.
export function openMenu({ anchor, point, label, items, returnTo, onClose }) {
  const menu = document.createElement("div")
  menu.className = "popup popup--menu"
  menu.setAttribute("role", "menu")
  menu.setAttribute("aria-label", label)
  const buttons = []
  items.forEach(item => {
    if (item === "-") {
      const line = document.createElement("div")
      line.className = "popup__divider"
      line.setAttribute("role", "separator")
      menu.append(line)
      return
    }
    const button = document.createElement(item.href ? "a" : "button")
    if (item.href) Object.assign(button, { href: item.href, ...(item.newTab && { target: "_blank", rel: "noopener noreferrer" }) })
    else button.type = "button"
    button.className = "popup__item" + (item.danger ? " popup__item--danger" : "")
    button.setAttribute("role", "menuitem")
    button.tabIndex = -1
    button.textContent = item.label
    button.addEventListener("click", event => {
      if (!item.href) event.preventDefault()
      popup.close({ refocus: !item.keepFocus })
      item.action?.()
    })
    buttons.push(button)
    menu.append(button)
  })
  menu.addEventListener("keydown", event => {
    const at = buttons.indexOf(document.activeElement)
    const go = index => buttons[(index + buttons.length) % buttons.length].focus()
    if (event.key === "ArrowDown") go(at + 1)
    else if (event.key === "ArrowUp") go(at - 1)
    else if (event.key === "Home") go(0)
    else if (event.key === "End") go(buttons.length - 1)
    else if (event.key === "Escape" || event.key === "Tab") popup.close()
    else return
    event.preventDefault()
    event.stopPropagation()
  })
  const popup = track(menu, returnTo || anchor, onClose)
  place(menu, anchor, point)
  buttons[0]?.focus()
  return popup
}

// Places a popup again once its content changed size (M6: the formula
// editor grows the "Add a field" panel).
export function reposition(element, anchor) {
  place(element, anchor)
}

// A small panel with a title; build(body, popup) fills it.
export function openPanel({ anchor, title, build, returnTo, onClose }) {
  const panel = document.createElement("div")
  panel.className = "popup popup--panel"
  panel.setAttribute("role", "dialog")
  panel.setAttribute("aria-label", title)
  const heading = document.createElement("h2")
  heading.className = "popup__title"
  heading.textContent = title
  const body = document.createElement("div")
  body.className = "popup__body"
  panel.append(heading, body)
  panel.addEventListener("keydown", event => {
    event.stopPropagation()
    if (event.key === "Escape") {
      event.preventDefault()
      popup.close()
    } else if (event.key === "Tab") {
      const focusable = [ ...panel.querySelectorAll("button, input, select, textarea, a[href]") ].filter(el => !el.disabled && shown(el))
      const first = focusable[0], last = focusable[focusable.length - 1]
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus() }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus() }
    }
  })
  const popup = track(panel, returnTo || anchor, onClose)
  build(body, popup)
  place(panel, anchor)
  ;[ ...panel.querySelectorAll("input, select, button") ].find(shown)?.focus()
  return popup
}

// Whether a control is drawn (a part of a panel may be hidden until needed).
const shown = el => el.checkVisibility?.() ?? true

// Small builders for panel contents.
export function element(tag, attributes = {}, ...children) {
  const el = document.createElement(tag)
  Object.entries(attributes).forEach(([ name, value ]) => {
    if (name === "text") el.textContent = value
    else if (name === "className") el.className = value
    else if (name.startsWith("on")) el.addEventListener(name.slice(2), value)
    else if (value !== false && value !== null && value !== undefined) el.setAttribute(name, value === true ? "" : value)
  })
  el.append(...children.filter(Boolean))
  return el
}

export function select(label, options, value, attributes = {}) {
  const el = element("select", { className: "input", "aria-label": label, ...attributes })
  options.forEach(([ text, optionValue ]) => {
    const option = element("option", { value: optionValue, text })
    if (Array.isArray(value) ? value.includes(optionValue) : String(optionValue) === String(value ?? "")) option.selected = true
    el.append(option)
  })
  return el
}
