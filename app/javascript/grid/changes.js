// Live changes from the table's stream, mixed into Grid. A changed value
// updates the cached row and, on screen, the cell, with a brief highlight
// when someone else made it; an edit of our own comes back with the value
// we already show and changes nothing. A cell being edited is never drawn
// over: the value is held for when the member finishes. Rows added, removed
// or moved are read again for the lines on screen. When a change could move
// a row in or out of the view's filter or order, a quiet hint offers to
// refresh rather than the grid jumping.
export default {
  heard(signal) {
    switch (signal.event) {
      case "changed": return signal.rows ? this.heardChanges(signal) : this.heardChange(signal)
      case "clearing": return this.heardClearing(signal)
      case "cleared": return this.heardCleared(signal)
      case "created": case "trashed": case "restored": case "moved": return this.soon(() => this.refreshVisible())
      case "fields": return this.soon(() => this.reloadShape())
      case "view": if (signal.view === this.view.id && signal.by !== this.memberId) this.soon(() => this.reloadShape())
        return
      case "closed": return this.lost()
    }
  },

  // The member may no longer see this table (a share removed, the table
  // restricted or moved away): the rows go, editing stops, and the grid says
  // so once. Nothing is retried; a reload shows what they may see now.
  lost() {
    if (this.closed) return
    this.closed = true
    clearTimeout(this.soonTimer)
    this.editor?.cancel()
    this.editable = false
    this.ctx.editable = false
    this.element.dataset.live = "closed"
    this.listening?.then(subscription => subscription.unsubscribe())
    this.source.clear()
    this.source.total = 0
    this.source.groups = null
    this.updateDisplay()
    this.repaint()
    this.hint(false)
    this.say("This table is no longer available to you. Reload the page to see what you can.")
  },

  // Several signals in a burst (a paste) make one read.
  soon(action) {
    clearTimeout(this.soonTimer)
    this.soonTimer = setTimeout(action, 150)
  },

  heardChange({ row: id, changed, by }) {
    const keys = Object.keys(changed)
    const row = this.source.find(id)
    if (row) {
      const flash = []
      let redraw = false
      keys.forEach(key => {
        const value = changed[key]
        if (this.editing?.rowId === id && this.editing.key === key) {
          this.editing.held = { value, by }
          return
        }
        if (JSON.stringify(row.values[key] ?? null) === JSON.stringify(value ?? null)) return
        row.values = { ...row.values, [key]: value }
        if (this.fields.find(field => field.primary)?.key === key) row.title = value || ""
        redraw = true
        if (by !== this.memberId) flash.push(key)
      })
      if (redraw) this.redrawRow(id, flash)
    }
    if (keys.some(key => this.queryKeys().has(key))) this.hint(true)
  },

  // A change to many rows at once (a large clear): the same values in each.
  heardChanges({ rows, changed, by }) {
    rows.forEach(row => this.heardChange({ row, changed, by }))
  },

  // A clear running in the background: its progress, for the member who
  // started it; at the end everyone reads the rows on screen again.
  heardClearing({ job, done, total }) {
    if (job === this.clearing?.job) this.say(`Clearing… ${done.toLocaleString()} of ${total.toLocaleString()} rows done.`)
  },

  // A job can finish before its own request has answered; it is kept until
  // that answer names it.
  heardCleared(signal) {
    if (signal.job === this.clearing?.job) this.clearDone(signal)
    else if (signal.by === this.memberId) (this.clearedJobs ||= new Map()).set(signal.job, signal)
    this.soon(() => this.refreshVisible())
  },

  clearDone({ count, error }) {
    this.clearing = null
    this.say(error || `Cleared ${count === 1 ? "1 value" : `${count.toLocaleString()} values`}.`)
  },

  // The fields the view's filters, sorts and grouping read.
  queryKeys() {
    const { filters, sorts, group_by: group } = this.view
    return new Set([ ...filters.map(f => f.field), ...sorts.map(s => s.field), group?.field ].filter(Boolean))
  }
}
