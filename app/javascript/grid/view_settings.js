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
    } else if (name === "summaries") {
      next.summaries = Object.fromEntries(Object.entries({ ...(view.summaries || {}), ...value }).filter(([ , fn ]) => fn !== null))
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

// A filter is { field, op, value }, or a group { any: [filters] } that holds
// when any of its filters does (#77); the list's items all hold.
const filterKey = filter => (Array.isArray(filter?.any) ? { any: filter.any.map(filterKey) } : [ filter?.field, filter?.op, filter?.value ])
const sameFilter = (a, b) => JSON.stringify(filterKey(a)) === JSON.stringify(filterKey(b))

// The filters a list holds, groups opened up.
export function conditionsOf(filters) {
  return (filters || []).flatMap(filter => (Array.isArray(filter?.any) ? filter.any : [ filter ]))
}

// A list as the filter panel shows it: { match: "all" | "any", conditions },
// or null when it mixes the two in a way the panel cannot (set through the API).
export function filterShape(filters) {
  const list = filters || []
  if (list.every(filter => !Array.isArray(filter?.any))) return { match: "all", conditions: list }
  if (list.length === 1) return { match: "any", conditions: list[0].any }
  return null
}

// The list for a match and its conditions: "any" groups two or more.
export function filtersFor(match, conditions) {
  return match === "any" && conditions.length > 1 ? [ { any: conditions } ] : conditions
}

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

// The operations that turn one list of sorts into another, including pure
// reorderings. Kept sorts stay in place; moved or new sorts are emitted from
// right to left so each sort's `before` target is already in place when the
// server applies add_sorts in order.
export function sortChanges(before, after) {
  const removed = before.filter(old => !after.some(sort => sort.field === old.field)).map(old => old.field)
  const kept = keptSortFields(before, after)
  const added = []
  for (let k = after.length - 1; k >= 0; k--) {
    if (kept.has(after[k].field)) continue
    added.push({ ...after[k], before: after[k + 1]?.field ?? null })
  }
  return { remove_sorts: removed, add_sorts: added }
}

// The largest set of sorts present in both lists with the same direction and
// relative order, so only truly changed or moved sorts are re-inserted.
function keptSortFields(before, after) {
  const same = after.map(sort => ({
    field: sort.field,
    at: before.findIndex(old => old.field === sort.field && old.direction === sort.direction)
  })).filter(item => item.at >= 0)
  if (same.length === 0) return new Set()
  const best = same.map(item => [ item ])
  for (let i = 0; i < same.length; i++) {
    for (let j = 0; j < i; j++) {
      if (same[j].at < same[i].at && best[j].length + 1 >= best[i].length) {
        best[i] = [ ...best[j], same[i] ]
      }
    }
  }
  const longest = best.reduce((a, b) => (b.length >= a.length ? b : a), [])
  return new Set(longest.map(item => item.field))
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
