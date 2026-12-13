import { applySettings, sortChanges, filterChanges } from "grid/view_settings"

// Private filters and sorts for one member on one view, kept in sessionStorage
// so trying a filter or sort never changes the shared view for everyone else,
// and viewers can filter and sort too. Editors can save their private changes
// for everyone (sending only the incremental filter/sort diff), or anyone can
// reset back to the shared view.

const storageKey = (memberId, tableId, viewId) => `datum.private_view.${memberId}.${tableId}.${viewId}`
const sameList = (a, b) => JSON.stringify(a || []) === JSON.stringify(b || [])

export class PrivateView {
  constructor(memberId, tableId, savedView) {
    this.memberId = memberId
    this.tableId = tableId
    this.saved = savedView
    this.draft = this.read()
    this.sortFirst = false
    this.prune()
  }

  get key() {
    return storageKey(this.memberId, this.tableId, this.saved.id)
  }

  // The view with any private filter or sort overrides applied.
  get effective() {
    return {
      ...this.saved,
      ...(this.hasFilters ? { filters: this.draft.filters } : {}),
      ...(this.hasSorts ? { sorts: this.draft.sorts } : {})
    }
  }

  get hasFilters() {
    return Array.isArray(this.draft.filters) && !sameList(this.draft.filters, this.saved.filters)
  }

  get hasSorts() {
    return Array.isArray(this.draft.sorts) && !sameList(this.draft.sorts, this.saved.sorts)
  }

  get active() {
    return this.hasFilters || this.hasSorts
  }

  // Applies a filter or sort patch privately and persists it for this tab.
  // Answers whether the effective filters or sorts changed.
  apply(patch, fields = []) {
    const before = this.effective
    const next = applySettings(before, patch, fields)
    if ("filters" in patch || "add_filters" in patch || "remove_filters" in patch) {
      this.draft.filters = next.filters
    }
    if ("sorts" in patch || "add_sorts" in patch || "remove_sorts" in patch) {
      this.draft.sorts = next.sorts
      if (patch.add_sorts?.some(sort => sort.first)) this.sortFirst = true
    }
    this.prune()
    this.write()
    const after = this.effective
    return !sameList(before.filters, after.filters) || !sameList(before.sorts, after.sorts)
  }

  // Updates the underlying shared view (after a save or live reload) and drops
  // any private filter or sort referencing a field that was deleted.
  sync(savedView, fields = null) {
    this.saved = savedView
    if (fields && fields.length) {
      const keys = new Set(fields.map(field => field.key))
      if (Array.isArray(this.draft.filters)) this.draft.filters = this.draft.filters.filter(filter => keys.has(filter.field))
      if (Array.isArray(this.draft.sorts)) this.draft.sorts = this.draft.sorts.filter(sort => keys.has(sort.field))
    }
    this.prune()
    this.write()
  }

  // Drops all private filter/sort overrides and returns to the shared view.
  reset() {
    this.draft = {}
    this.sortFirst = false
    this.write()
  }

  // Incremental PATCH payload to save private filters and sorts for everyone
  // without clobbering another member's concurrent changes.
  savePatch() {
    const patch = {}
    if (this.hasFilters) Object.assign(patch, filterChanges(this.saved.filters, this.draft.filters))
    if (this.hasSorts) {
      const changes = sortChanges(this.saved.sorts, this.draft.sorts)
      if (this.sortFirst && changes.add_sorts.length && changes.add_sorts[0].before === null) {
        changes.add_sorts[0] = { ...changes.add_sorts[0], first: true }
      }
      Object.assign(patch, changes)
    }
    return patch
  }

  // Query string parameters for overridden filters and/or sorts.
  appendParams(params) {
    if (this.hasFilters) params.set("filters", JSON.stringify(this.draft.filters))
    if (this.hasSorts) params.set("sorts", JSON.stringify(this.draft.sorts))
    return params
  }

  // Body overrides for POST /pages/:id/clear.
  clearOverrides() {
    const overrides = {}
    if (this.hasFilters) overrides.filters = this.draft.filters
    if (this.hasSorts) overrides.sorts = this.draft.sorts
    return overrides
  }

  prune() {
    if (Array.isArray(this.draft.filters) && sameList(this.draft.filters, this.saved.filters)) delete this.draft.filters
    if (Array.isArray(this.draft.sorts) && sameList(this.draft.sorts, this.saved.sorts)) {
      delete this.draft.sorts
      this.sortFirst = false
    }
  }

  read() {
    try {
      const raw = sessionStorage.getItem(this.key)
      if (!raw) return {}
      const parsed = JSON.parse(raw)
      if (!parsed || typeof parsed !== "object") return {}
      const draft = {}
      if (Array.isArray(parsed.filters)) draft.filters = parsed.filters
      if (Array.isArray(parsed.sorts)) draft.sorts = parsed.sorts
      return draft
    } catch { return {} }
  }

  write() {
    try {
      if (this.active) sessionStorage.setItem(this.key, JSON.stringify(this.draft))
      else sessionStorage.removeItem(this.key)
    } catch {}
  }
}
