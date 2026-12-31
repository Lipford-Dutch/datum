// What was typed before the page's scripts were ready. A field takes typing
// as soon as it is drawn, but its form's controller, which saves it and asks
// before leaving, may come seconds later on a slow first visit. When it does,
// it asks here what has changed already and takes it as typed just then.
//
// A field counts when its value is not the one the server sent. A browser
// also puts values back by itself, after a reload or on Back; those are old
// (they were saved or left behind, and someone else may have changed the
// field since), so they must not save. Two things keep them out: the forms
// that ask here say autocomplete="off", which tells the browser not to put them
// back, and what it puts back all the same is undone (undoPutBack).

// Whether a field was changed from what the server sent. The browser may
// write a value its own way (a date's seconds, a line's end), so it is
// compared with the sent one written the same way.
export function edited(field) {
  if (field.type === "file") return field.files.length > 0
  if (field.type === "checkbox" || field.type === "radio") return field.checked !== field.defaultChecked
  if (field.tagName === "SELECT") {
    const options = [ ...field.options ]
    if (field.multiple) return options.some(option => option.selected !== option.defaultSelected)
    return field.selectedIndex !== Math.max(options.findLastIndex(option => option.defaultSelected), options.length ? 0 : -1)
  }
  const sent = field.cloneNode()
  sent.value = field.defaultValue
  return field.value !== sent.value
}

const FIELDS = "input:not([type=hidden]):not([type=submit]):not([type=button]), textarea, select"

// The form's fields typed in so far.
export const typedEarly = form => acted() ? changedIn(form) : []

function changedIn(form) {
  return [ ...form.querySelectorAll(FIELDS) ].filter(field => field.name && !field.disabled && edited(field))
}

// The rich text editor takes typing only once its own script is here, but
// that can be before the form's controller: which forms' editors changed.
const written = new WeakSet()
document.addEventListener("lexxy:change", event => {
  const form = event.target.closest("form")
  if (form) written.add(form)
})

export const writtenEarly = form => written.has(form)

// Until the member has done anything on the page, no value in it is typed:
// one the server did not send was put back, and the field gets the server's.
// Browsers put them back at different moments of a load, so each is looked at.
const ASKING = "form[data-controller~=autosave], form[data-controller~=row-form], form[data-controller~=setting]"

function undoPutBack() {
  if (acted()) return
  document.querySelectorAll(ASKING).forEach(form => changedIn(form).forEach(reset))
}

// The browser counts what the member did in this document since it began, also
// before this script: presses, and input from a tool that presses nothing.
// (navigator.userActivation does not do: it is carried over from the page
// before.) Of one that does not count, only a page come back to, or loaded
// again, has values put back.
const DONE = [ "keydown", "pointerdown", "mousedown", "touchstart", "click", "beforeinput", "input" ]
let heard = false
DONE.forEach(type => window.addEventListener(type, event => { heard ||= event.isTrusted }, { capture: true, passive: true }))

export function acted() {
  if (heard) return true
  if (performance.eventCounts) return DONE.some(type => performance.eventCounts.get(type) > 0)
  return performance.getEntriesByType("navigation")[0]?.type === "navigate"
}

function reset(field) {
  if (field.type === "file") field.value = ""
  else if (field.type === "checkbox" || field.type === "radio") field.checked = field.defaultChecked
  else if (field.tagName === "SELECT") [ ...field.options ].forEach(option => { option.selected = option.defaultSelected })
  else field.value = field.defaultValue
}

undoPutBack()
document.addEventListener("DOMContentLoaded", undoPutBack)
window.addEventListener("load", undoPutBack)
window.addEventListener("pageshow", undoPutBack)
