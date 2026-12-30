import { cellFor } from "grid/cells"
import { toTsv, fromTsv } from "grid/tsv"
import { confirm } from "confirm"

const STALE = "These rows have changed. Refresh and select again."

// Copy, paste and clearing, mixed into Grid. What counts is the selection,
// not the rows the browser happens to have loaded.
//
// Copying gives the selection as tab-separated text, the way spreadsheets
// read it, loading the rows it needs first (at most COPY_ROWS rows, and it
// says so when it stops there). Pasting writes the text into the selection
// (one value or a block that fits it a whole number of times fills it, as a
// spreadsheet does; otherwise it goes once, from the top left) in one request
// that reports each refused value and saves the rest; rows past the last are
// added, after asking when there are more than ASK_OVER. Delete clears the
// selection on the server (Rows::Clear), asking first above ASK_CLEAR cells;
// it and the bulk actions name the selected rows as selection() sends them.
const ASK_OVER = 20
export const MAXIMUM_ROWS = 500 // as Rows::Batch
const COPY_ROWS = 10_000
const ASK_CLEAR = 1_000

export default {
  // The row places (indexes in the view's order) the selection covers, top
  // to bottom: group headings and rows of folded groups are not selected.
  selectedRows(range = this.range()) {
    const places = []
    for (let line = Math.max(0, range.top); line <= range.bottom; line++) {
      const item = this.display.item(line)
      if (item.row !== undefined) places.push(item.row)
    }
    return places
  },

  async copy(event) {
    if (this.editor || this.active.r < 0) return
    event.preventDefault()
    const range = this.range()
    const columns = this.columns.list.slice(range.left, range.right + 1)
    const all = this.selectedRows(range)
    const places = all.slice(0, COPY_ROWS)
    const capped = all.length > places.length ? ` Only the first ${COPY_ROWS.toLocaleString()} rows were copied.` : ""
    const ready = places.every(place => this.source.loaded(place))
    if (ready) {
      event.clipboardData.setData("text/plain", this.copyText(places, columns))
      return this.say(`Copied ${this.cellCount(places.length * columns.length)}.${capped}`)
    }

    // The clipboard event is over once rows have to be fetched; the text goes
    // through the Clipboard API when the browser offers it.
    this.say(`Loading ${places.length.toLocaleString()} rows to copy…`)
    await this.source.ensure(places[0], places[places.length - 1])
    if (!places.every(place => this.source.loaded(place))) return this.say("Some rows could not be loaded. Copy again in a moment.")
    if (!navigator.clipboard) return this.say("The rows are loaded. Copy again to put them on the clipboard.")
    try {
      await navigator.clipboard.writeText(this.copyText(places, columns))
      this.say(`Copied ${this.cellCount(places.length * columns.length)}.${capped}`)
    } catch {
      this.say("The rows are loaded. Copy again to put them on the clipboard.")
    }
  },

  copyText(places, columns) {
    return toTsv(places.map(place => {
      const row = this.source.row(place)
      return columns.map(column => cellFor(column.field).text(row.values[column.field.key], column.field, this.ctx, row))
    }))
  },

  cellCount(count) {
    return count === 1 ? "1 cell" : `${count.toLocaleString()} cells`
  },

  async paste(event) {
    if (this.editor || !this.editable || this.active.r < 0) return
    const text = event.clipboardData.getData("text/plain")
    if (!text) return
    event.preventDefault()
    const range = this.range()
    const selected = this.selectedRows(range)
    if (selected.length === 0) return this.say("Paste into a row, not a group heading.")

    const block = fromTsv(text)
    const width = Math.max(...block.map(line => line.length))
    const selectedWidth = range.right - range.left + 1
    const fills = (selected.length > 1 || selectedWidth > 1) && selected.length % block.length === 0 && selectedWidth % width === 0
    const lines = fills ? selected.map((_, k) => Array.from({ length: selectedWidth }, (_, j) => block[k % block.length][j % width] ?? "")) : block
    const columns = this.columns.list.slice(range.left, range.left + Math.max(...lines.map(line => line.length)))
    const leftOut = lines.reduce((sum, line) => sum + Math.max(0, line.length - columns.length), 0)
    if (lines.length > MAXIMUM_ROWS) return this.say(`Paste at most ${MAXIMUM_ROWS} rows at a time.`)

    // Filling goes into the selected rows; a block goes on down from the first.
    const start = selected[0]
    const places = fills ? selected : lines.map((_, k) => start + k).filter(place => place < this.source.total)
    const adding = lines.length - places.length
    if (adding > ASK_OVER && !await confirm(`Add ${adding} new rows for the pasted text?`, { action: "Add rows", danger: false })) return

    if (places.length) await this.source.ensure(places[0], places[places.length - 1])
    const rows = places.flatMap((place, k) => {
      const row = this.source.row(place)
      return row ? [ { id: row.id, values: this.pastedValues(columns, lines[k]) } ] : []
    })
    const add = lines.slice(places.length).map(line => ({ values: this.pastedValues(columns, line) }))
    await this.sendCells({ rows, add }, "Pasted", leftOut)

    // The pasted area is selected, from its top left.
    const last = places.length ? places[places.length - 1] + add.length : start + add.length - 1
    this.anchor = { r: this.display.lineOf(start) ?? range.top, c: range.left }
    this.active = { r: this.display.lineOf(last) ?? this.anchor.r + lines.length - 1, c: range.left + columns.length - 1 }
    this.clampActive()
    this.render()
    this.paintSelection()
  },

  pastedValues(columns, line) {
    return Object.fromEntries(columns.map((column, k) => [ column.field.key, line[k] ?? "" ]).filter((_, k) => k < line.length))
  },

  // Sends a batch of cells (Rows::Batch) and shows what came of it.
  async sendCells(batch, verb, leftOut = 0) {
    this.say(verb === "Filled" ? "Filling…" : "Pasting…")
    const noted = this.noteCells(batch.rows)
    const answer = await this.history.write("PATCH", `/pages/${this.tableId}/cells`, batch)
    noted(answer)
    if (!answer.ok) {
      this.say(`Not saved: ${answer.errors.join(" ")}`)
      this.refreshVisible()
      return
    }
    const { rows, added, refused, saved } = answer.data
    this.refused.clear()
    refused.forEach(({ row, field, message }) => field && this.refused.set(`${row}:${field}`, message))
    rows.forEach(row => this.source.replace(row))
    this.keepUnsaved()
    this.repaint()
    if (added.length) await this.refreshVisible()
    else this.soonSummaries()
    const said = [ `${verb} ${saved === 1 ? "1 value" : `${saved} values`}.` ]
    if (added.length) said.push(`Added ${added.length === 1 ? "1 row" : `${added.length} rows`}.`)
    if (leftOut > 0) said.push(`${leftOut === 1 ? "1 value" : `${leftOut} values`} past the last field ${leftOut === 1 ? "was" : "were"} left out.`)
    if (refused.length) said.push(`${refused.length === 1 ? "1 refused" : `${refused.length} refused`}: ${[ ...new Set(refused.map(item => item.message)) ].join(" ")}`)
    this.say(said.join(" "))
  },

  // Delete: every editable cell in the selection made blank, on the server,
  // in the rows selected (see selection), whether loaded here or not.
  async clearSelection() {
    if (!this.editable || this.active.r < 0) return
    const range = this.range()
    const keys = this.columns.list.slice(range.left, range.right + 1)
      .filter(column => !column.field.system && cellFor(column.field).editor).map(column => column.field.key)
    const places = this.selectedRows(range)
    if (keys.length === 0 || places.length === 0) return
    const cells = places.length * keys.length
    if (cells > ASK_CLEAR && !await confirm(`Clear ${cells.toLocaleString()} cells?`, { action: "Clear" })) return

    const selection = await this.selection(places)
    if (selection.problem) return this.say(selection.problem)
    const before = places.filter(place => this.source.loaded(place)).map(place => this.source.row(place)).filter(Boolean)
      .map(row => [ row.id, keys.map(key => [ key, row.values[key] ]) ])
    const lists = keys.filter(key => [ "link", "attachment" ].includes(this.fields.find(field => field.key === key)?.type))
    const notes = before.map(([ id ]) => keys.map(key => {
      if (!lists.includes(key)) return this.noteSaving(id, key, null)
      this.applyValue(id, key, null)
      return this.noteSaving(id, key)
    }))
    this.say("Clearing…")
    const answer = await this.history.write("POST", `/pages/${this.tableId}/clear`, { ...selection, fields: keys })
    const not = (answer.data?.refused || []).map(cell => cell.field)
    notes.forEach(cells => cells.forEach((saved, j) => saved(answer.ok && !not.includes(keys[j]) ? null : undefined)))
    if (answer.status === 409) {
      // The rows moved under the selection: nothing was cleared.
      before.forEach(([ id, values ]) => values.forEach(([ key, value ]) => this.savingAt(id, key) || this.applyValue(id, key, value)))
      return this.say(answer.errors.join(" "))
    }
    if (!answer.ok) {
      this.say(`Not cleared: ${answer.errors.join(" ")}`)
      return this.refreshVisible()
    }
    if (answer.status === 202) return this.watchTask(answer.data.task)
    const refused = (answer.data.refused || []).map(cell => cell.message).join(" ") // M6: a link to rows you cannot see
    this.say(`Cleared ${answer.data.cleared === 1 ? "1 value" : `${answer.data.cleared.toLocaleString()} values`}.${refused ? ` ${refused}` : ""}`)
    this.refreshVisible()
  },

  // What a request that acts on the selected rows sends (#94): the ids of
  // the rows loaded here, the rows the person sees even after an edit took
  // one out of the view's filter or order. Rows not loaded (Ctrl+A over
  // thousands) go as places, [first, last, first id, last id]: each run
  // reaches to the loaded selected row on either side, and the server
  // refuses the request when other rows are at its ends now. The view's
  // filters and sorts as this grid has them go too, so the places are read
  // as the grid read them, with the view's total the grid read (#125): the
  // server refuses when the view has more or fewer rows now. Answers
  // { problem } instead, changing nothing, when the rows at a run's ends
  // could not be loaded, or when the grid knows its rows have changed since
  // it read them ("Rows have changed. Refresh") and some selected rows are
  // not loaded: what is there now was never on the person's screen.
  async selection(places) {
    let parts = this.selectionParts(places)
    if (parts.ranges.length && this.rowsChangedHere()) return { problem: STALE }
    if (parts.missing.length) {
      await Promise.all(parts.missing.map(place => this.source.ensure(place, place)))
      parts = this.selectionParts(places)
      if (parts.missing.length) return { problem: "Some rows could not be loaded. Try again." }
    }
    const selection = { view: this.view.id, row_ids: parts.ids, ...this.privateView.clearOverrides() }
    if (parts.ranges.length) Object.assign(selection, { ranges: parts.ranges, total: this.source.total })
    return selection
  },

  // Whether the "Rows have changed" hint is up: a change heard, or made
  // here, that may move rows in or out of the view, not yet read again.
  rowsChangedHere() {
    return Boolean(this.el.hint && !this.el.hint.hidden)
  },

  // { ids, ranges, missing }: the loaded rows' ids, the runs of places not
  // loaded with the ids at their ends, and the places whose rows those ends
  // still need.
  selectionParts(places) {
    const rowAt = place => (this.source.loaded(place) ? this.source.row(place) : null)
    const next = (k, step) => (places[k + step] === places[k] + step ? rowAt(places[k + step]) : null)
    const ids = [], ranges = [], missing = []
    for (let k = 0; k < places.length; k++) {
      const row = rowAt(places[k])
      if (row) {
        ids.push(row.id)
        continue
      }
      let end = k
      while (end + 1 < places.length && places[end + 1] === places[end] + 1 && !rowAt(places[end + 1])) end++
      const before = next(k, -1), after = next(end, 1)
      if (!before) missing.push(places[k])
      if (!after) missing.push(places[end])
      ranges.push([ before ? places[k] - 1 : places[k], after ? places[end] + 1 : places[end], before?.id, after?.id ])
      k = end
    }
    return { ids, ranges, missing }
  }
}
