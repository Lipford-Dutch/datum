// Carrying a row page's unsaved text across a change of layout (M14): when
// the grid gives way to the list on turning a tablet, a row open beside it
// opens as its own page, and what the member had typed there comes with it.
// The text waits in this tab's sessionStorage until that page takes it.
const KEY = "datum.carried"

function storage() {
  try { return window.sessionStorage } catch { return null }
}

// The row form in a side panel's frame, if it has changes: kept for that
// row's page. Answers the row's id when there was a form at all.
export function carryRowForm(frame) {
  const form = frame?.querySelector("form#row_values")
  if (!form) return null
  const row = form.action.match(/\/pages\/(\d+)\/values/)?.[1]
  const changed = [ ...form.elements ].filter(edited).map(field => [ field.id, field.type === "checkbox" ? field.checked : field.value ])
  if (row && changed.length) storage()?.setItem(KEY, JSON.stringify({ row, changed, files: [ ...form.querySelectorAll("input[type=file]") ].some(input => input.files.length) }))
  return row
}

function edited(field) {
  if (!field.id || field.disabled || field.type === "hidden" || field.type === "file") return false
  if (field.type === "checkbox" || field.type === "radio") return field.checked !== field.defaultChecked
  if (field.tagName === "SELECT") return [ ...field.options ].some(option => option.selected !== option.defaultSelected)
  return field.value !== field.defaultValue
}

// On a row's page: puts back what was carried for it, once. Answers whether
// anything was (and whether chosen files had to stay behind).
export function takeCarried(form, row) {
  const store = storage()
  const carried = JSON.parse(store?.getItem(KEY) || "null")
  if (!carried || String(carried.row) !== String(row)) return null
  store.removeItem(KEY)
  carried.changed.forEach(([ id, value ]) => {
    const field = form.querySelector(`#${CSS.escape(id)}`)
    if (!field) return
    if (field.type === "checkbox") field.checked = value
    else field.value = value
  })
  return { files: carried.files, ids: carried.changed.map(([ id ]) => id) }
}
