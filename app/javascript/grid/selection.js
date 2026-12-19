import { ROW_HEIGHT } from "grid/constants"

// The active cell and the selection, mixed into Grid. The header is line
// -1 and rows are lines 0 and on; one cell at a time is in the tab order
// (roving focus), and the selection is the rectangle from the anchor to it.
export default {
  clampActive() {
    if (!this.display) return
    const lines = this.display.count
    const cols = this.columns.list.length
    const clamp = position => {
      const r = Math.max(-1, Math.min(position.r, lines - 1))
      const top = r === -1 ? cols + (this.editable ? 1 : 0) : cols
      return { r, c: Math.max(0, Math.min(position.c, top - 1)) }
    }
    this.active = clamp(this.active)
    this.anchor = clamp(this.anchor)
  },

  // The selected rectangle: { top, bottom, left, right } (lines and columns).

  range() {
    const { active: a, anchor: b } = this
    return { top: Math.min(a.r, b.r), bottom: Math.max(a.r, b.r), left: Math.min(a.c, b.c), right: Math.max(a.c, b.c) }
  },

  selected(line, c) {
    const range = this.range()
    return line >= range.top && line <= range.bottom && c >= range.left && c <= range.right && line >= 0
  },

  // Marks the active cell and the selection, and keeps one cell in the tab order.

  paintSelection() {
    const focusInside = this.viewport.contains(document.activeElement) && !this.editor
    let target = null
    for (const [ line, el ] of this.rendered) target = this.paintLine(line, el) || target
    for (const cell of this.headRow.children) {
      if (!cell.dataset.c) continue
      const active = this.active.r === -1 && Number(cell.dataset.c) === this.active.c
      cell.tabIndex = active ? 0 : -1
      cell.classList.toggle("grid-head__cell--active", active)
      if (active) target = cell
    }
    if (!target && this.display?.count === 0) target = this.headRow.querySelector("[data-c]")
    if (target) target.tabIndex = 0
    if (target && focusInside && document.activeElement !== target) target.focus({ preventScroll: true })
    this.updateCount()
    this.updateBulkBar()
  },

  // One line's part of the selection; answers its active cell, if it has it.

  paintLine(line, el) {
    const range = this.range()
    const single = range.top === range.bottom && range.left === range.right
    const inRows = !single && line >= range.top && line <= range.bottom
    let target = null
    for (const cell of el.children) {
      if (!cell.dataset.c) continue
      const c = Number(cell.dataset.c)
      const active = line === this.active.r && (c === this.active.c || Boolean(cell.dataset.group))
      const fill = this.fillRange
      cell.classList.toggle("grid-cell--fill", Boolean(fill && line >= fill.top && line <= fill.bottom &&
        c >= fill.left && c <= fill.right && !cell.hasAttribute("aria-readonly") && !cell.dataset.group))
      const chosen = inRows && c >= range.left && c <= range.right
      cell.classList.toggle("grid-cell--active", active)
      cell.classList.toggle("grid-cell--selected", chosen)
      // The outside edges of the selection, drawn as one outline.
      cell.classList.toggle("grid-cell--edge-top", chosen && line === range.top)
      cell.classList.toggle("grid-cell--edge-bottom", chosen && line === range.bottom)
      cell.classList.toggle("grid-cell--edge-left", chosen && c === range.left)
      cell.classList.toggle("grid-cell--edge-right", chosen && c === range.right)
      cell.setAttribute("aria-selected", String(active || chosen))
      cell.tabIndex = active ? 0 : -1
      // The active cell takes typed text itself (an input method, text
      // inserted without a key), which opens its editor: see textIn.
      if (active && this.typeableAt(line, c)) {
        cell.contentEditable = "true"
        cell.spellcheck = false
      } else if (cell.hasAttribute("contenteditable")) {
        cell.removeAttribute("contenteditable")
      }
      if (active) target = cell
    }
    this.paintHandle(line, el, range)
    return target
  },

  activeCell() {
    if (this.active.r === -1) return this.headRow.querySelector(`[data-c="${this.active.c}"]`)
    return this.rendered.get(this.active.r)?.querySelector(`[data-c="${this.active.c}"], [data-group]`) || null
  },

  // Moves the active cell (extend: keep the anchor, growing the selection).

  moveTo(r, c, { extend = false } = {}) {
    this.closeProblem()
    this.active = { r, c }
    this.clampActive()
    if (!extend || this.active.r === -1) this.anchor = { ...this.active }
    this.reveal()
    this.render()
    this.paintSelection()
    this.activeCell()?.focus({ preventScroll: true })
  },

  // Scrolls so the active cell is on screen.

  reveal() {
    const vp = this.viewport
    const { r, c } = this.active
    if (r >= 0) {
      const y = r * ROW_HEIGHT
      const room = vp.clientHeight - this.headHeight - this.summaryHeight
      if (y < vp.scrollTop) vp.scrollTop = y
      else if (y + ROW_HEIGHT > vp.scrollTop + room) vp.scrollTop = y + ROW_HEIGHT - room
    }
    const column = this.columns.list[c]
    if (column && c >= this.columns.frozen) {
      const from = vp.scrollLeft + this.columns.frozenWidth
      if (column.left < from) vp.scrollLeft = column.left - this.columns.frozenWidth
      else if (column.left + column.width > vp.scrollLeft + vp.clientWidth) vp.scrollLeft = column.left + column.width - vp.clientWidth
    }
  },

  focus() {
    this.activeCell()?.focus({ preventScroll: true })
  },

  focusIn(event) {
    const cell = event.target.closest?.("[data-c]")
    if (!cell || this.editor) return
    const line = cell.closest(".grid-row--head") ? -1 : Number(cell.closest("[data-line]")?.dataset.line)
    if (Number.isNaN(line)) return
    const c = Number(cell.dataset.c)
    if (line !== this.active.r || c !== this.active.c) {
      if (this.selected(line, c)) return
      this.active = { r: line, c }
      this.anchor = { ...this.active }
      this.paintSelection()
    }
  }
}
