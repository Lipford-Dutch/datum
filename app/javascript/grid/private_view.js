import { patchView } from "grid/view_patch"
import { applySettings, sortChanges, filterChanges } from "grid/view_settings"
import { ROW_HEIGHTS } from "grid/constants"

// What one member changed of one view for themselves alone (#77, #102), kept
// in sessionStorage so trying a change never changes the shared view for
// everyone else, and viewers can change it too: its filters, sorts, group,
// row height, which fields show and their order, field widths, frozen fields
// and summaries. Each changed part also snapshots the shared value it started
// from (base), so "Save for everyone" sends only the change from that base
// and never undoes what another editor saved in the meantime.

// The parts, in the order the bar names them.
export const PARTS = [ "filters", "sorts", "group_by", "hidden_fields", "field_order", "row_height", "field_widths", "frozen_fields", "summaries" ]
// The parts the server reads rows, summaries, places and exports with.
const READ = [ "filters", "sorts", "group_by", "summaries", "hidden_fields", "field_order" ]
// The parts whose change means the rows are read again.
const QUERY = [ "filters", "sorts", "group_by" ]
// Which part each kind of change sends changes (View#apply's names).
const PART_OF = {
  filters: "filters", add_filters: "filters", remove_filters: "filters",
  sorts: "sorts", add_sorts: "sorts", remove_sorts: "sorts",
  hidden_fields: "hidden_fields", hide: "hidden_fields", show: "hidden_fields",
  field_order: "field_order", move_field: "field_order",
  group_by: "group_by", row_height: "row_height", field_widths: "field_widths", frozen_fields: "frozen_fields", summaries: "summaries"
}

// Said when sync answers that something was dropped.
export const DROPPED = "Some of your own changes to this view no longer fit its fields and were reset."

const storageKey = (memberId, tableId, viewId) => `datum.private_view.${memberId}.${tableId}.${viewId}`
const clone = value => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)))
const sortedObject = value => Object.fromEntries(Object.entries(value && typeof value === "object" ? value : {}).filter(([ , v ]) => v !== null && v !== "none").sort(([ a ], [ b ]) => a.localeCompare(b)))

export class PrivateView {
  constructor(memberId, tableId, savedView) {
    this.memberId = memberId
    this.tableId = tableId
    this.saved = savedView
    this.fields = []
    this.draft = this.read()
    this.prune()
  }

  get key() {
    return storageKey(this.memberId, this.tableId, this.saved.id)
  }

  // A part's value as it is compared: two that show the same are the same.
  canonical(part, value) {
    switch (part) {
      case "group_by": return value?.field ? { field: value.field, direction: value.direction || "asc" } : null
      case "row_height": return ROW_HEIGHTS[value] ? value : "compact"
      case "hidden_fields": return [ ...new Set(value || []) ].sort()
      case "field_order": {
        const keys = this.fields.filter(field => !field.primary).map(field => field.key)
        const order = value || []
        return keys.length ? [ ...order.filter(key => keys.includes(key)), ...keys.filter(key => !order.includes(key)) ] : order
      }
      case "field_widths": case "summaries": return sortedObject(value)
      case "frozen_fields": return Math.max(1, Number(value) || 1)
      default: return value || []
    }
  }

  same(part, a, b) {
    return JSON.stringify(this.canonical(part, a)) === JSON.stringify(this.canonical(part, b))
  }

  // Whether this member has a part of their own.
  has(part) {
    return part in this.draft.values && !this.same(part, this.draft.values[part], this.saved[part])
  }

  get hasFilters() { return this.has("filters") }
  get hasSorts() { return this.has("sorts") }

  // The parts that differ from the shared view.
  get parts() {
    return PARTS.filter(part => this.has(part))
  }

  get active() {
    return this.parts.length > 0
  }

  // The view with this member's own parts in place of the shared ones.
  get effective() {
    const view = { ...this.saved }
    this.parts.forEach(part => { view[part] = this.draft.values[part] })
    return view
  }

  // Applies a change privately and keeps it for this tab. Answers whether
  // the rows must be read again (the filters, sorts or group changed).
  apply(patch, fields = []) {
    if (fields.length) this.fields = fields
    this.pendingEdits?.push(clone(patch))
    const before = this.effective
    const next = applySettings(before, patch, this.fields)
    const touched = new Set(Object.keys(patch).map(name => PART_OF[name]).filter(Boolean))
    touched.forEach(part => {
      if (!(part in this.draft.base)) this.draft.base[part] = clone(this.saved[part]) ?? null
      this.draft.values[part] = next[part] ?? null
    })
    if (patch.add_sorts?.some(sort => sort.first)) this.draft.sortFirst = true
    this.prune()
    this.write()
    const after = this.effective
    return QUERY.some(part => !this.same(part, before[part], after[part]))
  }

  // Updates the shared view under this member's parts (after a save or a
  // live change) and drops what no longer fits the table's fields. Answers
  // whether a part that decides which rows show, or how, was dropped.
  sync(savedView, fields = null) {
    this.saved = savedView
    const before = this.parts
    let dropped = false
    if (fields && fields.length) {
      this.fields = fields
      const byKey = new Map(fields.map(field => [ field.key, field ]))
      const validCondition = filter => {
        const field = byKey.get(filter?.field)
        return Boolean(field && field.operators.includes(filter.op))
      }
      const validFilter = filter => (Array.isArray(filter?.any) ? filter.any.length > 0 && filter.any.every(validCondition) : validCondition(filter))
      const validSort = sort => Boolean(byKey.get(sort.field)?.sortable)
      const keep = (part, test) => [ this.draft.values, this.draft.base ].forEach(store => {
        if (!Array.isArray(store[part])) return
        const kept = store[part].filter(test)
        if (store === this.draft.values && kept.length < store[part].length && QUERY.includes(part)) dropped = true
        store[part] = kept
      })
      const keepKeys = (part) => [ this.draft.values, this.draft.base ].forEach(store => {
        if (store[part] && typeof store[part] === "object") store[part] = Object.fromEntries(Object.entries(store[part]).filter(([ key ]) => byKey.has(key)))
      })
      keep("filters", validFilter)
      keep("sorts", validSort)
      keep("hidden_fields", key => byKey.has(key))
      keep("field_order", key => byKey.has(key))
      keepKeys("field_widths")
      keepKeys("summaries")
      const group = this.draft.values.group_by
      if (group && !byKey.get(group.field)?.sortable) {
        delete this.draft.values.group_by
        delete this.draft.base.group_by
        dropped = true
      }
    }
    this.prune()
    this.write()
    return dropped && before.length > 0
  }

  // Drops every private part and returns to the shared view.
  reset() {
    if (this.pendingEdits) this.pendingEdits.length = 0
    this.draft = { values: {}, base: {} }
    this.write()
  }

  get saving() { return Boolean(this.pendingEdits) }

  // Replay only edits made during the request on top of the returned view.
  // Even an edit back to the old shared value matters: prune drops it locally.
  async save(patch, options) {
    const edits = []
    this.pendingEdits = edits
    let answer
    try {
      answer = await patchView(this.tableId, this.saved.id, patch, options)
    } finally {
      this.pendingEdits = null
    }
    if (answer.ok && !options.left()) {
      this.saved = answer.data.view
      this.reset()
      edits.forEach(edit => this.apply(edit))
    }
    return answer
  }

  // The PATCH that saves every private part for everyone in one request,
  // each as a change from its base so another member's changes stay.
  savePatch() {
    const patch = {}
    const { values } = this.draft
    const base = part => (part in this.draft.base ? this.draft.base[part] : this.saved[part])
    if (this.has("filters")) {
      const changes = filterChanges(base("filters") || [], values.filters)
      if (changes.remove_filters.length || changes.add_filters.length) Object.assign(patch, changes)
    }
    if (this.has("sorts")) {
      const changes = sortChanges(base("sorts") || [], values.sorts)
      if (this.draft.sortFirst && changes.add_sorts.length && values.sorts.length) {
        const firstField = values.sorts[0].field
        const entry = changes.add_sorts.find(sort => sort.field === firstField)
        if (entry && entry.before === null) entry.first = true
      }
      if (changes.remove_sorts.length || changes.add_sorts.length) Object.assign(patch, changes)
    }
    if (this.has("hidden_fields")) {
      const from = base("hidden_fields") || [], to = values.hidden_fields || []
      const hide = to.filter(key => !from.includes(key)), show = from.filter(key => !to.includes(key))
      if (hide.length) patch.hide = hide
      if (show.length) patch.show = show
    }
    ;[ "field_widths", "summaries" ].forEach(part => {
      if (!this.has(part)) return
      const from = sortedObject(base(part)), to = sortedObject(values[part])
      const changes = {}
      Object.keys(from).forEach(key => { if (!(key in to)) changes[key] = null })
      Object.entries(to).forEach(([ key, value ]) => { if (from[key] !== value) changes[key] = value })
      if (Object.keys(changes).length) patch[part] = changes
    })
    ;[ "group_by", "field_order", "row_height", "frozen_fields" ].forEach(part => {
      if (this.has(part)) patch[part] = values[part]
    })
    return patch
  }

  // Query string parameters for the private parts the server reads with.
  appendParams(params) {
    Object.entries(this.clearOverrides()).forEach(([ part, value ]) => params.set(part, JSON.stringify(value)))
    return params
  }

  // The same parts for a JSON body (a selection sent as places).
  clearOverrides() {
    return Object.fromEntries(READ.filter(part => this.has(part)).map(part => [ part, this.draft.values[part] ]))
  }

  // A part back at the shared value, or at the one it started from, is no
  // longer this member's own.
  prune() {
    const { values, base } = this.draft
    Object.keys(values).forEach(part => {
      if (!this.same(part, values[part], this.saved[part]) && !(part in base && this.same(part, values[part], base[part]))) return
      delete values[part]
      delete base[part]
      if (part === "sorts") delete this.draft.sortFirst
    })
    Object.keys(base).forEach(part => part in values || delete base[part])
    if (!("sorts" in values)) delete this.draft.sortFirst
  }

  // Reads the draft kept for this tab; one kept before #102 had only
  // filters and sorts, beside their bases.
  read() {
    const draft = { values: {}, base: {} }
    try {
      const parsed = JSON.parse(sessionStorage.getItem(this.key) || "null")
      if (!parsed || typeof parsed !== "object") return draft
      if (parsed.values && typeof parsed.values === "object") {
        PARTS.forEach(part => {
          if (part in parsed.values) draft.values[part] = parsed.values[part]
          if (parsed.base && part in parsed.base) draft.base[part] = parsed.base[part]
        })
      } else {
        if (Array.isArray(parsed.filters)) draft.values.filters = parsed.filters
        if (Array.isArray(parsed.baseFilters)) draft.base.filters = parsed.baseFilters
        if (Array.isArray(parsed.sorts)) draft.values.sorts = parsed.sorts
        if (Array.isArray(parsed.baseSorts)) draft.base.sorts = parsed.baseSorts
      }
      if (parsed.sortFirst) draft.sortFirst = true
    } catch {}
    return draft
  }

  write() {
    try {
      if (this.active) sessionStorage.setItem(this.key, JSON.stringify(this.draft))
      else sessionStorage.removeItem(this.key)
    } catch {}
  }
}
