import { cellFor } from "grid/cells"
import { openMenu, element } from "grid/menu"
import { get } from "grid/api"

// Column summary totals in the sticky grid footer (and group footers when
// grouped), mixed into Grid. Aggregations are computed on the server across
// all matching rows of the view (Rows::Summary) and formatted with each
// field's own cell formatter. Editors can choose and persist per-column
// summary functions on the view; viewers see the totals read-only.
const NUMERIC_TYPES = new Set([ "number", "currency", "percent", "autonumber" ])

const SHORT_LABELS = {
  count: "Count",
  filled: "Filled",
  empty: "Empty",
  sum: "Sum",
  avg: "Avg",
  min: "Min",
  max: "Max",
  checked: "Checked",
  unchecked: "Unchecked",
  percent_checked: "Checked"
}

const MENU_LABELS = {
  none: "None",
  count: "Count",
  filled: "Filled",
  empty: "Empty",
  sum: "Sum",
  avg: "Average",
  min: "Min",
  max: "Max",
  checked: "Checked",
  unchecked: "Unchecked",
  percent_checked: "% Checked"
}

function numericField(field) {
  if (NUMERIC_TYPES.has(field.type)) return true
  return (field.type === "formula" || field.type === "rollup") && Boolean(cellFor(field).numeric)
}

function functionsFor(field) {
  if (field.type === "checkbox") return [ "none", "count", "checked", "unchecked", "percent_checked" ]
  if (numericField(field)) return [ "none", "count", "filled", "empty", "sum", "avg", "min", "max" ]
  return [ "none", "count", "filled", "empty" ]
}

export default {
  hasActiveSummaries() {
    const summaries = this.source?.summaries
    if (!summaries) return false
    return this.columns?.list?.some(col => {
      const entry = summaries[col.field.key]
      return entry && entry.fn && entry.fn !== "none"
    }) || false
  },

  renderSummary() {
    if (!this.summary || !this.summaryRow) return
    const summaries = this.source?.summaries
    if (!this.columns || this.columns.list.length === 0 || !summaries) {
      this.summary.hidden = true
      return
    }
    this.summary.hidden = false
    const { list, frozen } = this.columns
    const [ from, to ] = this.window
    const row = this.summaryRow
    row.style.width = `${this.columns.width + (this.editable ? 44 : 0)}px`
    row.replaceChildren()
    for (let c = 0; c < frozen; c++) row.append(this.summaryCell(c, summaries))
    if (from > frozen) row.append(this.spacer(list[from].left - this.columns.frozenWidth))
    for (let c = from; c < to; c++) row.append(this.summaryCell(c, summaries))
    if (to < list.length) row.append(this.spacer(this.columns.width - (list[to - 1]?.left ?? 0) - (list[to - 1]?.width ?? 0)))
    if (this.editable) row.append(element("div", { className: "grid-summary__cell grid-summary__tail" }))
  },

  summaryCell(c, summaries, { interactive = this.editable } = {}) {
    const column = this.columns.list[c]
    const field = column.field
    const type = cellFor(field)
    const entry = summaries?.[field.key]
    const fn = entry?.fn || "none"
    const tag = interactive ? "button" : "div"
    const cell = element(tag, {
      className: `grid-summary__cell grid-cell--${type.align}${c < this.columns.frozen ? " grid-cell--frozen" : ""}${c === this.columns.frozen - 1 ? " grid-cell--frozen-last" : ""}${interactive ? " grid-summary__cell--editable" : ""}`,
      "data-summary-field": field.key,
      "data-summary-fn": fn
    })
    if (interactive) {
      cell.type = "button"
      cell.setAttribute("aria-haspopup", "menu")
      cell.setAttribute("aria-label", `${field.name} summary: ${MENU_LABELS[fn] || "None"}`)
      cell.addEventListener("click", event => {
        event.stopPropagation()
        this.openSummaryMenu(field, cell)
      })
    }
    cell.style.width = `${column.width}px`
    if (c < this.columns.frozen) cell.style.left = `${column.left}px`

    if (entry && fn !== "none") {
      const label = element("span", { className: "grid-summary__label", text: SHORT_LABELS[fn] || fn })
      const value = element("span", { className: "grid-summary__value" })
      this.formatSummaryValue(value, field, fn, entry.value)
      cell.append(label, value)
    } else if (interactive) {
      cell.append(element("span", { className: "grid-summary__placeholder", text: "Calculate" }))
    }
    return cell
  },

  formatSummaryValue(el, field, fn, value) {
    if (value === null || value === undefined) {
      el.textContent = "—"
      return
    }
    if ([ "count", "filled", "empty", "checked", "unchecked" ].includes(fn)) {
      el.textContent = Number(value).toLocaleString()
      return
    }
    if (fn === "percent_checked") {
      el.textContent = `${Number(value).toLocaleString(undefined, { maximumFractionDigits: 1 })}%`
      return
    }
    // Numeric aggregations (sum, avg, min, max): format with the field's exact cell formatter.
    const num = fn === "avg" && (field.options?.decimals === null || field.options?.decimals === undefined)
      ? Math.round(Number(value) * 100) / 100
      : Number(value)
    cellFor(field).draw(el, num, field, this.ctx, null)
  },

  openSummaryMenu(field, anchor) {
    if (!this.editable) return
    const current = this.source?.summaries?.[field.key]?.fn || "none"
    const items = functionsFor(field).map(fn => ({
      label: `${fn === current ? "✓ " : ""}${MENU_LABELS[fn] || fn}`,
      action: () => this.setSummary(field, fn)
    }))
    openMenu({ anchor, label: `Summary for ${field.name}`, items, returnTo: anchor })
  },

  // #102: only for this member until saved for everyone; the totals are read again.
  setSummary(field, fn) {
    this.applyPrivate({ summaries: { [field.key]: fn } })
  },

  fillGroupSummary(el, item) {
    const { groupFooter: group } = item
    el.className = "grid-row grid-row--group-summary"
    delete el.dataset.row
    el.dataset.filled = "true"
    el.dataset.layout = ""
    el.setAttribute("aria-level", "2")
    const { list, frozen } = this.columns
    const [ from, to ] = this.window
    const summaries = group.summaries || {}
    el.replaceChildren()
    for (let c = 0; c < frozen; c++) el.append(this.summaryCell(c, summaries, { interactive: false }))
    if (from > frozen) el.append(this.spacer(list[from].left - this.columns.frozenWidth))
    for (let c = from; c < to; c++) el.append(this.summaryCell(c, summaries, { interactive: false }))
  },

  soonSummaries() {
    clearTimeout(this.summaryTimer)
    this.summaryTimer = setTimeout(() => this.refreshSummaries(), 150)
  },

  async refreshSummaries() {
    if (this.closed || !this.source) return
    const sep = this.rowsUrl().includes("?") ? "&" : "?"
    const answer = await get(`${this.rowsUrl()}${sep}summaries_only=1`)
    if (!answer.ok || this.closed) return
    if (answer.data.summaries) this.source.summaries = answer.data.summaries
    if (answer.data.groups && this.source.groups) {
      this.source.groups = answer.data.groups
      this.updateDisplay()
      this.repaint()
    } else {
      this.renderSummary()
    }
  }
}
