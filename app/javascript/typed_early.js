// What was typed before the page's scripts were ready. A field takes typing
// as soon as it is drawn, but its form's controller, which saves it and asks
// before leaving, may come seconds later on a slow first visit. When it does,
// it asks here what has changed already and takes it as typed just then.
//
// A field counts when its value is not the one the server sent. A browser
// also puts values back by itself, after a reload or on Back; those are old
// (they were saved or left behind, and someone else may have changed the
// field since), so they must not save. The forms that ask here say
// autocomplete="off", which tells the browser not to put them back.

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

// The form's fields changed so far.
export function typedEarly(form) {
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
