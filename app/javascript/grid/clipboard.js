import { cellFor } from "grid/cells"
import { toTsv, fromTsv } from "grid/tsv"
import { send } from "grid/api"

// Copy and paste, mixed into Grid. Copying gives the selection as
// tab-separated text, the way spreadsheets read it. Pasting writes the text
// from the active cell on, every value cast by its field on the server, in
// one request that reports each refused value and saves the rest; rows past
// the last are added, after asking when there are more than ASK_OVER.
const ASK_OVER = 20
const MAXIMUM_ROWS = 500

export default {
  copy(event) {
    if (this.editor || this.active.r < 0) return
    const range = this.range()
    const columns = this.columns.list.slice(range.left, range.right + 1)
    const lines = []
    for (let line = Math.max(0, range.top); line <= range.bottom; line++) {
      const item = this.display.item(line)
      if (item.group) continue
      const row = this.source.loaded(item.row) ? this.source.row(item.row) : null
      if (!row) {
        this.say("Some of those rows were still loading. Copy again in a moment.")
        event.preventDefault()
        return
      }
      lines.push(columns.map(column => cellFor(column.field).text(row.values[column.field.key], column.field, this.ctx, row)))
    }
    event.clipboardData.setData("text/plain", toTsv(lines))
    event.preventDefault()
    this.say(`Copied ${lines.length * columns.length === 1 ? "1 cell" : `${lines.length * columns.length} cells`}.`)
  },

  async paste(event) {
    if (this.editor || !this.editable || this.active.r < 0) return
    const text = event.clipboardData.getData("text/plain")
    if (!text) return
    event.preventDefault()
    const values = fromTsv(text)
    const range = this.range()
    const first = this.display.item(Math.max(0, range.top))
    if (first.row === undefined) return this.say("Paste into a row, not a group heading.")

    const columns = this.columns.list.slice(range.left, range.left + Math.max(...values.map(line => line.length)))
    const left = values.reduce((sum, line) => sum + Math.max(0, line.length - columns.length), 0)
    const start = first.row
    const existing = Math.max(0, Math.min(values.length, this.source.total - start))
    const adding = values.length - existing
    if (values.length > MAXIMUM_ROWS) return this.say(`Paste at most ${MAXIMUM_ROWS} rows at a time.`)
    if (adding > ASK_OVER && !window.confirm(`Add ${adding} new rows for the pasted text?`)) return

    await this.source.ensure(start, start + existing - 1)
    const rows = []
    for (let k = 0; k < existing; k++) {
      const row = this.source.row(start + k)
      if (row) rows.push({ id: row.id, values: this.pastedValues(columns, values[k]) })
    }
    const add = values.slice(existing).map(line => ({ values: this.pastedValues(columns, line) }))
    await this.sendCells({ rows, add }, "Pasted", left)
    this.anchor = { r: this.active.r, c: range.left }
    this.active = { r: this.active.r + values.length - 1, c: range.left + columns.length - 1 }
    this.clampActive()
    this.paintSelection()
  },

  pastedValues(columns, line) {
    return Object.fromEntries(columns.map((column, k) => [ column.field.key, line[k] ?? "" ]).filter((_, k) => k < line.length))
  },

  // Sends a batch of cells (Rows::Batch) and shows what came of it.
  async sendCells(batch, verb, leftOut = 0) {
    this.say(`${verb === "Pasted" ? "Pasting" : "Clearing"}…`)
    const answer = await send("PATCH", `/pages/${this.tableId}/cells`, batch)
    if (!answer.ok) {
      this.say(`Not saved: ${answer.errors.join(" ")}`)
      this.refreshVisible()
      return
    }
    const { rows, added, refused, saved } = answer.data
    this.refused.clear()
    refused.forEach(({ row, field, message }) => field && this.refused.set(`${row}:${field}`, message))
    rows.forEach(row => this.applyRow(row))
    if (added.length) await this.refreshVisible()
    const said = [ `${verb} ${saved === 1 ? "1 value" : `${saved} values`}.` ]
    if (added.length) said.push(`Added ${added.length === 1 ? "1 row" : `${added.length} rows`}.`)
    if (leftOut > 0) said.push(`${leftOut === 1 ? "1 value" : `${leftOut} values`} past the last field ${leftOut === 1 ? "was" : "were"} left out.`)
    if (refused.length) said.push(`${refused.length === 1 ? "1 refused" : `${refused.length} refused`}: ${[ ...new Set(refused.map(item => item.message)) ].join(" ")}`)
    this.say(said.join(" "))
  }
}
