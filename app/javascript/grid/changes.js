// Live changes from the table's stream, mixed into Grid. A changed value
// updates the cached row and, on screen, the cell, with a brief highlight
// when someone else made it; an edit of our own comes back with the value
// we already show and changes nothing. A cell being edited is never drawn
// over: the value is held for when the member finishes. Rows added, removed
// or moved are read again for the lines on screen. When a change could move
// a row in or out of the view's filter or order, a quiet hint offers to
// refresh rather than the grid jumping. Rows someone else added that land
// outside the lines on screen (below a small embedded grid, say) are said
// in the footer, "1 new row", with a button to go to them.
import { conditionsOf } from "grid/view_settings"

export default {
  heard(signal) {
    if (signal.event !== "task" && signal.event !== "closed") this.refreshMatches() // #101: Find's matches follow the rows
    switch (signal.event) {
      case "changed": return signal.rows ? this.heardChanges(signal) : this.heardChange(signal)
      case "task": return this.heardTask(signal.task)
      case "recalculated": return this.heardRecalculated(signal)
      case "created": return this.soon(() => this.refreshVisible().then(() => this.heardNewRows(signal)))
      case "trashed": case "restored": case "moved": return this.soon(() => this.refreshVisible())
      case "fields": return this.soonShape()
      case "view": if (signal.view === this.view.id && signal.by !== this.memberId) this.soonShape()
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
    clearTimeout(this.shapeTimer)
    const text = this.editor?.typed()
    this.editor?.destroy()
    this.editor = null
    this.editing = null
    this.cancelFill?.()
    this.history = null
    this.editable = false
    this.ctx.editable = false
    this.element.dataset.live = "closed"
    this.listening?.then(subscription => subscription.unsubscribe())
    this.source.clear()
    this.source.total = 0
    this.source.groups = null
    this.source.summaries = null
    this.updateDisplay()
    this.repaint()
    this.hint(false)
    const sentence = "This table is no longer available to you. Reload the page to see what you can."
    this.say(sentence)
    if (text) this.giveBack(`${sentence} Your edit was not saved.`, text)
    this.addings.forEach(held => this.endAdding(held, `${sentence} The new row's text was not saved.`))
  },

  // Several signals in a burst (a paste) make one read.
  soon(action) {
    clearTimeout(this.soonTimer)
    this.soonTimer = setTimeout(() => {
      this.soonTimer = null
      action()
    }, 150)
  },

  // The fields and the view have a timer of their own: reading the rows alone
  // must not take the place of reading them.
  soonShape() {
    clearTimeout(this.shapeTimer)
    this.shapeTimer = setTimeout(() => this.reloadShape(), 150)
  },

  heardChange(change) {
    this.source.heard(change)
    this.applyChange(change)
  },

  applyChange({ row: id, changed, by, reread }) {
    const keys = Object.keys(changed)
    const row = this.source.find(id)
    // Values from another table are not in the signal: read the row again (M6),
    // unless a read is waiting already.
    if (reread && row && !this.soonTimer) this.soon(() => this.refreshVisible())
    if (row) {
      const flash = []
      let redraw = false
      keys.forEach(key => {
        const value = changed[key]
        if (this.editing?.rowId === id && this.editing.key === key) {
          this.editing.held = { value, by }
          return
        }
        if (by === this.memberId && this.savingAt(id, key)) return // an earlier change of ours
        if (JSON.stringify(row.values[key] ?? null) === JSON.stringify(value ?? null)) return
        row.values = { ...row.values, [key]: value }
        if (this.fields.find(field => field.primary)?.key === key) row.title = value || ""
        redraw = true
        if (by !== this.memberId) flash.push(key)
      })
      if (redraw) {
      this.redrawRow(id, flash)
      this.soonSummaries()
    }
    }
    if (keys.some(key => this.queryKeys().has(key))) this.hint(true)
  },

  // Rows added by someone else that are not on screen, said once with a
  // way to them. A row not loaded (sorted far away) is reached by its place
  // when known, else the end, where an unsorted view adds rows.
  heardNewRows({ row, rows, by }) {
    if (by === this.memberId || this.closed || !this.display) return
    const first = Math.floor(this.viewport.scrollTop / this.rowHeight)
    const last = first + Math.max(0, Math.floor((this.viewport.clientHeight - this.headHeight) / this.rowHeight) - 1)
    const unseen = (rows || [ row ]).filter(id => {
      const line = this.lineOfRow(id)
      return line === null || line < first || line > last
    })
    if (unseen.length === 0) return
    const text = unseen.length === 1 ? "1 new row" : `${unseen.length.toLocaleString()} new rows`
    this.say(text, { label: "Show", action: () => {
      const line = this.lineOfRow(unseen[unseen.length - 1])
      this.moveTo(line ?? this.display.count - 1, 0)
      this.say("")
    } })
  },

  // Lookups, rollups and formulas worked out again after someone's write
  // (M6): new values for rows on screen, and rows to read again when their
  // values come from another table.
  heardRecalculated({ values, reread, reread_all: all }) {
    Object.entries(values || {}).forEach(([ id, changed ]) => this.heardChange({ row: Number(id), changed, by: null }))
    if (all || (reread || []).some(id => this.source.find(id))) this.soon(() => this.refreshVisible())
  },

  // A change to many rows at once (a large clear): the same values in each.
  heardChanges({ rows, changed, by }) {
    rows.forEach(row => this.heardChange({ row, changed, by }))
  },

  // The fields the view's filters, sorts and grouping read.
  queryKeys() {
    const { filters, sorts, group_by: group } = this.view
    return new Set([ ...conditionsOf(filters).map(f => f.field), ...sorts.map(s => s.field), group?.field ].filter(Boolean))
  }
}
