import { openMenu, element } from "grid/menu"
import { send } from "grid/api"
import { BLOCK } from "grid/rows"
import { toast } from "toast"
import { leaveRow } from "row_forms"
import { addressOf, VERB } from "web_address"

// Rows from the grid, mixed into Grid: adding one at the end or below the
// active row, the row menu (open, duplicate, delete), dragging a row to a
// new place when the view has no sort, and the side panel that shows a
// row's page without leaving the grid.
export default {
  // A drag handle before the title, when rows can be reordered here.
  rowControls(row) {
    if (!this.sortable) return []
    const grip = element("span", { className: "grid-grip", "data-grip": row.id, "aria-hidden": "true", title: "Drag to move the row" })
    grip.append(this.icon("grip-vertical"))
    return [ grip ]
  },

  rowMenu(line, point) {
    const row = this.rowAt(line)
    if (!row) return
    const anchor = this.activeCell() || this.viewport
    const items = [
      { label: "Open row", action: () => this.openRow(row.id), keepFocus: true },
      { label: "Open as a page", href: `/pages/${row.id}` }
    ]
    const field = this.columns.list[this.active.c]?.field
    const address = field && addressOf(field.type, row.values[field.key])
    if (address) items.unshift({ label: `${VERB[field.type]} ${row.values[field.key]}`, href: address, newTab: field.type === "url" }, "-")
    if (this.editable) {
      const selectedCount = this.selectedRows().length
      items.push(
        "-",
        { label: "Insert a row below", action: () => this.insertBelow(), keepFocus: true },
        { label: "Duplicate row", action: () => this.duplicateRow(row), keepFocus: true }
      )
      if (selectedCount > 1) {
        const label = `${selectedCount.toLocaleString()} rows`
        items.push(
          "-",
          { label: `Edit ${label}…`, action: () => this.openBulkEdit(anchor), keepFocus: true },
          { label: `Move ${label} to trash`, danger: true, action: () => this.bulkTrashRows() }
        )
      } else {
        items.push({ label: "Delete row", danger: true, action: () => this.deleteRow(row) })
      }
    }
    openMenu({ anchor, point, label: `Row ${row.title || "Untitled"}`, items, returnTo: anchor })
  },

  // Adds a row (values: { key => value }) and, unless the view has a sort,
  // puts it just before the row before (nil: last). Then shows it and
  // answers its line, or null when the view's filter leaves it out.
  async addRowWith(values, before) {
    const answer = await send("POST", `/pages/${this.tableId}/rows`, { values })
    if (!answer.ok) {
      this.say(`Not added: ${answer.errors.join(" ")}`)
      return null
    }
    const id = answer.data.row.id
    if (before && this.sortable) await send("PATCH", `/pages/${id}/move`, { before_id: before })
    this.source.total += 1
    this.updateDisplay()
    await this.refreshAround(id)
    const line = this.lineOfRow(id)
    if (line === null) this.say("The row is added. This view's filter does not show it.")
    return line
  },

  // Reads the rows around a row's new place (or the end) and draws them.
  async refreshAround(id) {
    await this.refreshVisible()
    if (this.lineOfRow(id) !== null) return
    const last = Math.max(0, this.source.total - 1)
    await this.source.refresh(Math.max(0, last - (BLOCK - 1)), last)
    this.loaded()
  },

  // "Add a row": a new row at the end, its first cell ready to type in.
  async addRow() {
    const line = await this.addRowWith({}, null)
    if (line === null) return
    this.moveTo(line, 0)
    this.startEdit("")
  },

  // Shift+Enter: a new row just below the active one.
  async insertBelow() {
    const line = this.active.r
    const below = this.display.item(line + 1)
    const next = below && below.row !== undefined ? this.source.row(below.row) : null
    const added = await this.addRowWith({}, next?.id)
    if (added !== null) this.moveTo(added, this.active.c)
  },

  async duplicateRow(row) {
    const values = {}
    this.fields.forEach(field => {
      const value = row.values[field.key]
      if (field.system || field.type === "attachment" || value === null || value === undefined || value === false) return
      values[field.key] = typeof value === "number" ? String(value) : value
    })
    const index = this.source.indexOf(row.id)
    const next = index === undefined ? null : this.source.row(index + 1)
    const line = await this.addRowWith(values, next?.id)
    if (line !== null) this.moveTo(line, this.active.c)
  },

  async deleteRow(row) {
    const answer = await send("DELETE", `/pages/${row.id}`)
    if (!answer.ok) return this.say(`Not deleted: ${answer.errors.join(" ")}`)
    const title = row.title || "Untitled"
    this.say(`${title} is in the trash.`)
    toast(`${title} is in the trash.`, { label: "Undo", action: () => this.restoreRow(row.id, title) })
    if (this.el.panel && !this.el.panel.hidden && this.openRowId === row.id) this.closeRow()
    this.source.total = Math.max(0, this.source.total - 1)
    this.updateDisplay()
    await this.refreshVisible()
    this.moveTo(this.active.r, this.active.c)
  },

  // Undoing a delete: the row comes back from the trash, where it was.
  async restoreRow(id, title) {
    const answer = await send("POST", `/trash/pages/${id}/restoration`)
    if (!answer.ok) return toast(`${title} could not be restored: ${answer.errors.join(" ")}`)
    if (!this.viewport?.isConnected) return toast(`${title} is restored.`)
    this.source.total += 1
    this.updateDisplay()
    await this.refreshAround(id)
    this.say(`${title} is restored.`)
    const line = this.lineOfRow(id)
    if (line !== null) this.moveTo(line, this.active.c)
  },

  // Dragging a row by its handle to a new place (only with no sort or grouping).
  dragRow(event) {
    event.preventDefault()
    const id = Number(event.target.closest("[data-grip]").dataset.grip)
    const from = this.lineOfRow(id)
    const marker = element("div", { className: "grid-drop grid-drop--row" })
    marker.style.width = `${this.columns.width}px`
    let target = from
    const move = over => {
      const y = over.clientY - this.viewport.getBoundingClientRect().top - this.headHeight + this.viewport.scrollTop
      target = Math.max(0, Math.min(this.display.count, Math.round(y / this.rowHeight)))
      marker.style.top = `${target * this.rowHeight}px`
      if (!marker.isConnected) this.layer.append(marker)
    }
    const up = async () => {
      document.removeEventListener("pointermove", move)
      document.removeEventListener("pointerup", up)
      marker.remove()
      if (target === from || target === from + 1) return
      const before = target < this.display.count ? this.rowAt(target) : null
      if (target < this.display.count && !before) return
      const answer = await send("PATCH", `/pages/${id}/move`, { before_id: before ? before.id : "" })
      if (!answer.ok) return this.say(`Not moved: ${answer.errors.join(" ")}`)
      await this.refreshVisible()
      const line = this.lineOfRow(id)
      if (line !== null) this.moveTo(line, 0)
    }
    document.addEventListener("pointermove", move)
    document.addEventListener("pointerup", up)
  },

  // The row's page in the side panel; the grid stays as it is. A grid with
  // no panel (embedded in a page) opens the row as its page.
  async openRow(id, { keepFocus = false } = {}) {
    if (this.el.panel && !this.el.panel.hidden && !(await leaveRow(this.el.panelFrame))) return
    const { panel, panelFrame, panelLink, panelTitle } = this.el
    if (!panel) return window.Turbo ? window.Turbo.visit(`/pages/${id}`) : window.location.assign(`/pages/${id}`)
    const row = this.source.find(id)
    this.openRowId = id
    panelTitle.textContent = row?.title || "Untitled"
    panelLink.href = `/pages/${id}`
    panelFrame.src = `/pages/${id}`
    // Each row starts at the top of the panel, also once its page has come.
    panel.scrollTop = 0
    panelFrame.loaded?.then(() => { if (this.openRowId === id) panel.scrollTop = 0 })
    panel.hidden = false
    this.element.classList.add("grid--panel-open")
    this.updatePanelNav()
    if (!keepFocus) this.el.panelClose.focus()
  },

  updatePanelNav() {
    const { panel, panelPrev, panelNext, panelPos } = this.el
    if (!panel || panel.hidden || !panelPrev || !panelNext) return
    const index = this.source.indexOf(this.openRowId)
    const total = this.source.total
    if (index === undefined || total === 0) {
      panelPrev.disabled = true
      panelNext.disabled = true
      if (panelPos) panelPos.textContent = ""
      return
    }
    panelPrev.disabled = index <= 0
    panelNext.disabled = index >= total - 1
    if (panelPos) panelPos.textContent = `${index + 1} of ${total.toLocaleString()}`
  },

  async stepRow(delta) {
    if (!this.el.panel || this.el.panel.hidden || this.steppingRow) return
    const index = this.source.indexOf(this.openRowId)
    if (index === undefined) return
    const target = index + delta
    if (target < 0 || target >= this.source.total) return
    this.steppingRow = true
    try {
      await this.source.ensure(target, target)
      const next = this.source.row(target)
      if (!next) return
      await this.openRow(next.id, { keepFocus: true })
      const line = this.lineOfRow(next.id)
      if (line !== null) {
        this.active = { r: line, c: this.active.c }
        this.anchor = { ...this.active }
        this.reveal()
        this.render()
        this.paintSelection()
      }
      if (document.activeElement?.disabled && this.el.panel.contains(document.activeElement)) {
        this.el.panelClose.focus()
      }
    } finally {
      this.steppingRow = false
    }
  },

  // Closes the panel once its row's changes are saved.
  async closeRow() {
    if (!this.el.panel || this.el.panel.hidden || !(await leaveRow(this.el.panelFrame))) return
    this.hideRow()
    this.focus()
  },

  hideRow() {
    const { panel, panelFrame } = this.el
    if (!panel || panel.hidden) return
    panel.hidden = true
    panelFrame.removeAttribute("src")
    panelFrame.replaceChildren()
    this.element.classList.remove("grid--panel-open")
  }
}

