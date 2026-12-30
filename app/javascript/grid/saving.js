import { stored } from "grid/editing"

// What this member has changed and the server has not answered yet, mixed
// into Grid. saving: "row:key" => the last change to that cell on its way.
//   shown  what the cell shows meanwhile (undefined: as it was)
//   saved  a promise of what the cell holds on the server because of it, or
//          undefined when it was not saved
//   from   (start) => a promise of the value that an edit of the cell begun
//          meanwhile starts from; start: what the cell showed as it began
// An edit of the cell that begins meanwhile starts from that, and nothing
// older is drawn over what is shown.
//
// The rule: what is sent as expected is only ever a value this person's own
// grid has shown, or what the server made of this person's own change. The
// server's answer can hold what someone else wrote (in a cell it refused, or
// had nothing to change in), and that must never be taken for seen.
//
// Linked rows and files stay out of this: their editors change one entry at a
// time, and add or remove it by what their list shows. Links are noted without
// shown, only for a fill to wait for (shownAsSaved); files are not noted.
const same = (one, other) => JSON.stringify(stored(one)) === JSON.stringify(stored(other))

export default {
  // Answers what to call once the server has answered: with what the cell
  // holds because of this change, or with nothing when it was not saved.
  // start, after: the value and the change this one began from.
  noteSaving(rowId, key, shown, { start = this.source.find(rowId)?.values[key] ?? null, after = this.savingAt(rowId, key) } = {}) {
    let settle
    const saved = new Promise(resolve => { settle = resolve })
    const from = async theirs => {
      const value = await saved
      if (value !== undefined) return value
      // Begun from a value that was never saved, or, past a refused paste, from the change before it.
      if (shown !== undefined && same(theirs, shown)) return after ? after.from(start) : start
      return shown === undefined && after && same(theirs, after.shown) ? after.from(theirs) : theirs
    }
    const saving = { rowId, key, shown, saved, from }
    this.saving.set(`${rowId}:${key}`, saving)
    if (shown !== undefined) this.applyValue(rowId, key, shown)
    return value => {
      if (this.savingAt(rowId, key) === saving) this.saving.delete(`${rowId}:${key}`)
      if (value !== undefined) this.forgetProblem(rowId, key)
      settle(value)
    }
  },

  // The same for the cells of a batch (Rows::Batch), rows: [{ id, values }];
  // shown: { key => what its cells show }. Answers what to call with the answer.
  noteCells(rows, shown = {}) {
    const notes = rows.flatMap(({ id, values }) => Object.keys(values).map(key => ({ id, key, saved: this.noteSaving(id, key, shown[key]) })))
    return answer => {
      const { rows = [], refused = [] } = answer.ok ? answer.data : {}
      const now = new Map(rows.map(row => [ row.id, row.values ]))
      const not = new Set(refused.map(({ row, field }) => `${row}:${field}`))
      notes.forEach(({ id, key, saved }) => saved(now.has(id) && !not.has(`${id}:${key}`) ? now.get(id)[key] ?? null : undefined))
    }
  },

  // Waits for the changes to these rows whose cells do not show them yet.
  async shownAsSaved(rowIds) {
    const waiting = [ ...this.saving.values() ].filter(({ rowId, shown }) => shown === undefined && rowIds.includes(rowId))
    await Promise.all(waiting.map(({ saved }) => saved))
  },

  savingAt(rowId, key) {
    return this.saving.get(`${rowId}:${key}`)
  },

  // Rows read from the server do not have these changes yet: they are put
  // back in the cache, before it is drawn.
  keepUnsaved() {
    this.saving.forEach(({ rowId, key, shown }) => {
      if (shown !== undefined) this.setValue(rowId, key, shown)
    })
  }
}
