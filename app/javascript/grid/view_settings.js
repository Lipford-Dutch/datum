// A view's settings with a change applied, the way the server applies it
// (View#apply): most settings replace what was there; field_widths merges
// (null removes a width); hide, show and move_field change one field each;
// remove_sorts, add_sorts, remove_filters and add_filters one sort or filter
// each (removals first). The grid sends only what changed, so two members
// changing different parts of a view both keep their change, and shows it
// at once this way.
export function applySettings(view, patch, fields) {
  const next = { ...view }
  const { remove_sorts: removeSorts, add_sorts: addSorts, remove_filters: removeFilters, add_filters: addFilters, ...rest } = patch
  if (removeSorts || addSorts) next.sorts = withSorts(view.sorts, removeSorts || [], addSorts || [])
  if (removeFilters || addFilters) next.filters = withFilters(view.filters, removeFilters || [], addFilters || [])
  Object.entries(rest).forEach(([ name, value ]) => {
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

const sameFilter = (a, b) => JSON.stringify([ a.field, a.op, a.value ]) === JSON.stringify([ b.field, b.op, b.value ])

function withSorts(sorts, removed, added) {
  const gone = [ ...removed, ...added.map(sort => sort.field) ]
  const list = sorts.filter(sort => !gone.includes(sort.field))
  added.forEach(({ field, direction, before, first }) => {
    const at = first ? 0 : list.findIndex(sort => sort.field === before)
    list.splice(at < 0 ? list.length : at, 0, { field, direction })
  })
  return list
}

function withFilters(filters, removed, added) {
  const list = [ ...filters ]
  removed.forEach(filter => {
    const at = list.findIndex(other => sameFilter(other, filter))
    if (at >= 0) list.splice(at, 1)
  })
  added.forEach(filter => list.some(other => sameFilter(other, filter)) || list.push(filter))
  return list
}

// The operations that turn one list of sorts into another.
export function sortChanges(before, after) {
  const kept = sort => before.some(old => old.field === sort.field && old.direction === sort.direction)
  const removed = before.filter(old => !after.some(sort => sort.field === old.field)).map(old => old.field)
  const added = after.map((sort, k) => ({ ...sort, before: after[k + 1]?.field ?? null })).filter(sort => !kept(sort))
  return { remove_sorts: removed, add_sorts: added }
}

// The operations that turn one list of filters into another.
export function filterChanges(before, after) {
  const left = [ ...after ]
  const removed = []
  before.forEach(filter => {
    const at = left.findIndex(other => sameFilter(other, filter))
    at >= 0 ? left.splice(at, 1) : removed.push(filter)
  })
  return { remove_filters: removed, add_filters: left }
}
