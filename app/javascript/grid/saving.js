// What this member has changed and the server has not answered yet, mixed
// into Grid. saving: "row:key" => the last change to that cell on its way,
// { rowId, key, shown, saved }. shown: what the cell shows meanwhile
// (undefined: as it was). saved: a promise of what the cell holds on the
// server after it. An edit of the cell that begins meanwhile starts from
// that, and nothing older is drawn over what is shown.
export default {
  // Answers what to call once the server has answered, with what the cell
  // holds there then.
  noteSaving(rowId, key, shown) {
    let settle
    const saving = { rowId, key, shown, saved: new Promise(resolve => { settle = resolve }) }
    this.saving.set(`${rowId}:${key}`, saving)
    if (shown !== undefined) this.applyValue(rowId, key, shown)
    return value => {
      if (this.savingAt(rowId, key) === saving) this.saving.delete(`${rowId}:${key}`)
      settle(value)
    }
  },

  // The same for the cells of a batch (Rows::Batch), rows: [{ id, values }];
  // shown: { key => what its cells show }. Answers what to call with the answer.
  noteCells(rows, shown = {}) {
    const notes = rows.flatMap(({ id, values }) => Object.keys(values).map(key => {
      const before = this.savingAt(id, key)?.saved ?? this.source.find(id)?.values[key] ?? null
      return { id, key, before, saved: this.noteSaving(id, key, shown[key]) }
    }))
    return answer => {
      const now = new Map((answer.ok ? answer.data.rows : []).map(row => [ row.id, row.values ]))
      notes.forEach(({ id, key, before, saved }) => saved(now.has(id) ? now.get(id)[key] ?? null : before))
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
