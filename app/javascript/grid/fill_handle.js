import { cellFor } from "grid/cells"
import { MAXIMUM_ROWS } from "grid/clipboard"

function writable(field) {
  return field && !field.system && field.type !== "attachment" && cellFor(field).editor
}

// Extend one edge at a time. The destination excludes the source rectangle.
function destination(range, r, c) {
  if (r > range.bottom) return { ...range, top: range.bottom + 1, bottom: r }
  if (r < range.top) return { ...range, top: r, bottom: range.top - 1 }
  if (c > range.right) return { ...range, left: range.right + 1, right: c }
  if (c < range.left) return { ...range, left: c, right: range.left - 1 }
}

export default {
  paintHandle(line, el, range) {
    const show = this.editable && range.top >= 0 && line === range.bottom && el.dataset.row &&
      writable(this.columns.list[range.right]?.field)
    const corner = show && el.querySelector(`[data-c="${range.right}"]`)
    if (!corner) {
      if (this.handle?.parentElement?.parentElement === el) this.handle.remove()
      return
    }
    if (this.handle?.parentElement === corner) return
    if (!this.handle) {
      this.handle = document.createElement("span")
      this.handle.className = "grid-fill-handle"
      this.handle.contentEditable = "false"
      this.handle.setAttribute("aria-hidden", "true")
      this.handle.title = "Drag to fill"
    }
    corner.append(this.handle)
  },

  dragFill(event) {
    event.preventDefault()
    if (!this.editable || this.editor) return
    this.focus()
    const source = this.range()
    let previous
    const move = over => {
      const cell = document.elementFromPoint(over.clientX, over.clientY)?.closest(".grid-cell")
      if (cell === previous) return
      previous = cell
      const row = cell?.closest("[data-line]")
      this.fillRange = row?.dataset.row && this.body.contains(row)
        ? destination(source, Number(row.dataset.line), Number(cell.dataset.c)) : null
      this.paintSelection()
    }
    const cancel = () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
      document.removeEventListener("pointercancel", cancel)
      window.removeEventListener("blur", cancel)
      this.cancelFill = null
      this.fillRange = null
      this.paintSelection()
    }
    const up = event => {
      move(event)
      const target = this.fillRange
      cancel()
      if (target) this.fillCells(source, target)
    }
    this.cancelFill = cancel
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
    document.addEventListener("pointercancel", cancel)
    window.addEventListener("blur", cancel)
  },

  async fillCells(source, target) {
    const from = this.selectedRows(source), into = this.selectedRows(target)
    if (!from.length || !into.length) return
    if (into.length > MAXIMUM_ROWS) return this.say(`Fill at most ${MAXIMUM_ROWS} rows at a time.`)
    const history = this.history
    await this.source.ensure(Math.min(from[0], into[0]), Math.max(from.at(-1), into.at(-1)))
    if (!this.editable || history !== this.history) return
    if (![...from, ...into].every(place => this.source.row(place))) return this.say("Some rows could not be loaded. Try again.")
    await this.shownAsSaved(from.map(place => this.source.row(place).id))
    if (!this.editable || history !== this.history) return
    const width = source.right - source.left + 1
    const rows = []
    for (const [i, place] of into.entries()) {
      // Start a partial repeat above or to the left at the end of the pattern.
      const offset = target.bottom < source.top ? i - into.length : i
      const row = this.source.row(from[(offset % from.length + from.length) % from.length])
      const values = {}
      for (let c = target.left; c <= target.right; c++) {
        const field = this.columns.list[c].field
        const original = this.columns.list[source.left + ((c - source.left) % width + width) % width].field
        if (!writable(field) || !writable(original)) continue
        const value = row.values[original.key]
        if (original.type === "link" && (value?.hidden || value?.more || value?.trashed)) continue
        const type = cellFor(original)
        // Keep ids, dates and lists intact within a column. Across fields,
        // use the same text conversion as copy and paste.
        values[field.key] = field === original
          ? (original.type === "link" ? type.input(value) : value)
          : type.text(value, original, this.ctx, row)
      }
      if (Object.keys(values).length) rows.push({ id: this.source.row(place).id, values })
    }
    if (!rows.length) return this.say("No editable cells to fill.")
    this.anchor = { r: Math.min(source.top, target.top), c: Math.min(source.left, target.left) }
    this.moveTo(Math.max(source.bottom, target.bottom), Math.max(source.right, target.right), { extend: true })
    await this.sendCells({ rows }, "Filled")
  }
}
