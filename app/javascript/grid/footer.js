import { cellFor } from "grid/cells"

// The line under the grid, mixed into Grid: the count of rows, of selected
// cells and their sum, the "rows have changed" hint, and what just happened.
export default {
  updateCount() {
    if (!this.display || !this.el.count) return
    const total = this.source.total
    let text = total === 1 ? "1 row" : `${total.toLocaleString()} rows`
    const range = this.range()
    const cells = (range.bottom - range.top + 1) * (range.right - range.left + 1)
    if (range.top >= 0 && cells > 1) {
      text += ` · ${cells.toLocaleString()} cells selected`
      const sum = this.selectionSum(range)
      if (sum !== null) text += ` · sum ${sum}`
    }
    if (this.el.count.textContent !== text) this.el.count.textContent = text
  },

  // The sum of the selected numbers, when every selected field is a number
  // and every row is loaded; exact to the most decimal places among them.

  selectionSum(range) {
    const columns = this.columns.list.slice(range.left, range.right + 1)
    if (!columns.every(column => cellFor(column.field).numeric)) return null
    let places = Math.max(0, ...columns.map(column => column.field.options?.decimals ?? 0))
    const values = []
    for (let line = range.top; line <= range.bottom; line++) {
      const item = this.display.item(line)
      if (item.group || item.groupFooter) continue
      const row = this.source.loaded(item.row) ? this.source.row(item.row) : null
      if (!row) return null
      columns.forEach(column => {
        const value = row.values[column.field.key]
        if (typeof value !== "number") return
        places = Math.max(places, (String(value).split(".")[1] || "").length)
        values.push(value)
      })
    }
    if (places > 10) return null
    const scale = 10 ** places
    const total = values.reduce((sum, value) => sum + Math.round(value * scale), 0) / scale
    return total.toLocaleString(undefined, { minimumFractionDigits: places, maximumFractionDigits: places })
  },

  // A quiet line under the grid: "rows have changed". hints: how often it was
  // asked for, so a read can tell whether that was after it began.
  hint(show) {
    if (show) this.hints = (this.hints || 0) + 1
    if (this.el.hint) this.el.hint.hidden = !show
  },

  // What just happened, with a button when there is something to do about it.
  say(text, action = null) {
    const status = this.el.status
    if (!status) return
    status.replaceChildren(text)
    this.el.typed?.replaceChildren() // it goes on from "Adding a row…" only
    if (action) {
      const button = document.createElement("button")
      button.type = "button"
      button.className = "button button--quiet"
      button.textContent = action.label
      button.addEventListener("click", () => action.action())
      status.append(" ", button)
    }
  }
}
