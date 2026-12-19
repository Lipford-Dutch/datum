import { applySettings, sortChanges, filterChanges } from "grid/view_settings"

// Private filters and sorts for one member on one view, kept in sessionStorage
// so trying a filter or sort never changes the shared view for everyone else,
// and viewers can filter and sort too. Each draft also snapshots the shared
// filters/sorts it started from (baseFilters / baseSorts), so "Save for
// everyone" sends only the incremental diff from that base and never deletes
// filters or sorts another editor saved in the meantime.

const storageKey = (memberId, tableId, viewId) => `datum.private_view.${memberId}.${tableId}.${viewId}`
const sameList = (a, b) => JSON.stringify(a || []) === JSON.stringify(b || [])
const cloneList = list => (Array.isArray(list) ? list.map(item => ({ ...item })) : [])

export class PrivateView {
  constructor(memberId, tableId, savedView) {
    this.memberId = memberId
    this.tableId = tableId
    this.saved = savedView
    this.draft = this.read()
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
      if (!Array.isArray(this.draft.baseFilters)) this.draft.baseFilters = cloneList(this.saved.filters)
      this.draft.filters = next.filters
    }
    if ("sorts" in patch || "add_sorts" in patch || "remove_sorts" in patch) {
      if (!Array.isArray(this.draft.baseSorts)) this.draft.baseSorts = cloneList(this.saved.sorts)
      this.draft.sorts = next.sorts
      if (patch.add_sorts?.some(sort => sort.first)) this.draft.sortFirst = true
    }
    this.prune()
    this.write()
    const after = this.effective
    return !sameList(before.filters, after.filters) || !sameList(before.sorts, after.sorts)
  }

  // Updates the underlying shared view (after a save or live reload) and drops
  // any private filter or sort that no longer fits the table's fields.
  sync(savedView, fields = null) {
    this.saved = savedView
    if (fields && fields.length) {
      const byKey = new Map(fields.map(field => [ field.key, field ]))
      const validCondition = filter => {
        const field = byKey.get(filter?.field)
        return Boolean(field && field.operators.includes(filter.op))
      }
      const validFilter = filter => (Array.isArray(filter?.any) ? filter.any.length > 0 && filter.any.every(validCondition) : validCondition(filter))
      const validSort = sort => Boolean(byKey.get(sort.field)?.sortable)
      if (Array.isArray(this.draft.filters)) this.draft.filters = this.draft.filters.filter(validFilter)
      if (Array.isArray(this.draft.baseFilters)) this.draft.baseFilters = this.draft.baseFilters.filter(validFilter)
      if (Array.isArray(this.draft.sorts)) this.draft.sorts = this.draft.sorts.filter(validSort)
      if (Array.isArray(this.draft.baseSorts)) this.draft.baseSorts = this.draft.baseSorts.filter(validSort)
    }
    this.prune()
    this.write()
  }

  // Drops all private filter/sort overrides and returns to the shared view.
  reset() {
    this.draft = {}
    this.write()
  }

  // Incremental PATCH payload to save private filters and sorts for everyone
  // without clobbering another member's concurrent changes.
  savePatch() {
    const patch = {}
    if (this.hasFilters) {
      const base = Array.isArray(this.draft.baseFilters) ? this.draft.baseFilters : this.saved.filters
      const changes = filterChanges(base, this.draft.filters)
      if (changes.remove_filters.length || changes.add_filters.length) Object.assign(patch, changes)
    }
    if (this.hasSorts) {
      const base = Array.isArray(this.draft.baseSorts) ? this.draft.baseSorts : this.saved.sorts
      const changes = sortChanges(base, this.draft.sorts)
      if (this.draft.sortFirst && changes.add_sorts.length && this.draft.sorts.length) {
        const firstField = this.draft.sorts[0].field
        const entry = changes.add_sorts.find(sort => sort.field === firstField)
        if (entry && entry.before === null) entry.first = true
      }
      if (changes.remove_sorts.length || changes.add_sorts.length) Object.assign(patch, changes)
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
    if (Array.isArray(this.draft.filters)) {
      const matchesSaved = sameList(this.draft.filters, this.saved.filters)
      const matchesBase = Array.isArray(this.draft.baseFilters) && sameList(this.draft.filters, this.draft.baseFilters)
      if (matchesSaved || matchesBase) {
        delete this.draft.filters
        delete this.draft.baseFilters
      }
    } else {
      delete this.draft.baseFilters
    }
    if (Array.isArray(this.draft.sorts)) {
      const matchesSaved = sameList(this.draft.sorts, this.saved.sorts)
      const matchesBase = Array.isArray(this.draft.baseSorts) && sameList(this.draft.sorts, this.draft.baseSorts)
      if (matchesSaved || matchesBase) {
        delete this.draft.sorts
        delete this.draft.baseSorts
        delete this.draft.sortFirst
      }
    } else {
      delete this.draft.baseSorts
      delete this.draft.sortFirst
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
      if (Array.isArray(parsed.baseFilters)) draft.baseFilters = parsed.baseFilters
      if (Array.isArray(parsed.sorts)) draft.sorts = parsed.sorts
      if (Array.isArray(parsed.baseSorts)) draft.baseSorts = parsed.baseSorts
      if (parsed.sortFirst) draft.sortFirst = true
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
