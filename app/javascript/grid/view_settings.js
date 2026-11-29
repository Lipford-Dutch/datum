// A view's settings with a change applied, the way the server applies it
// (View#apply): most settings replace what was there; field_widths merges
// (null removes a width); hide, show and move_field change one field each.
// The grid sends only what changed, so two members changing different
// fields of a view both keep their change, and shows it at once this way.
export function applySettings(view, patch, fields) {
  const next = { ...view }
  Object.entries(patch).forEach(([ name, value ]) => {
    if (name === "field_widths") {
      next.field_widths = Object.fromEntries(Object.entries({ ...view.field_widths, ...value }).filter(([ , width ]) => width !== null))
    } else if (name === "hide") {
      next.hidden_fields = [ ...new Set([ ...next.hidden_fields, ...value ]) ]
    } else if (name === "show") {
      next.hidden_fields = next.hidden_fields.filter(key => !value.includes(key))
    } else if (name === "move_field") {
      next.field_order = movedOrder(view.field_order, fields, value.field, value.before)
    } else {
      next[name] = value
    }
  })
  return next
}

function movedOrder(order, fields, key, before) {
  const keys = fields.filter(field => !field.primary).map(field => field.key)
  const full = [ ...order.filter(k => keys.includes(k)), ...keys.filter(k => !order.includes(k)) ].filter(k => k !== key)
  const at = before ? full.indexOf(before) : -1
  full.splice(at < 0 ? full.length : at, 0, key)
  return full
}
