import { Controller } from "@hotwired/stimulus"
import { Grid } from "grid/grid"
import { RowList } from "grid/list"
import { phone } from "phone"
import { settleRow } from "row_forms"

// The grid of a table's view. The page gives it the view, the
// members a person field can name, whether this member may edit, and the
// field types' names and icons; the fields and rows it reads as JSON. The work is in
// app/javascript/grid (Grid and the modules it mixes in). On a phone (phone.js),
// the same rows are a list of cards instead (RowList,
// M14); turning the phone or resizing the window switches between them.
export default class extends Controller {
  static targets = [ "toolbar", "bulk", "viewport", "list", "count", "status", "hint", "panel", "panelFrame", "panelLink", "panelTitle", "panelClose", "panelPrev", "panelNext", "panelPos", "icon" ]
  static values = { table: Number, view: Object, members: Array, types: Object, editable: Boolean, member: Number }

  connect() {
    this.media = phone()
    this.switch = () => this.changeLayout()
    this.media.addEventListener("change", this.switch)
    this.start()
  }

  // The width crossed the phone's: nothing typed is lost. An open cell edit
  // is saved first; refused, the grid stays (the cell says why). A row open
  // beside the grid opens as its page, the list's way, its changes saved.
  async changeLayout() {
    if (this.media.matches === (this.grid instanceof RowList)) return
    if (this.grid?.settle && !(await this.grid.settle())) return
    if (this.media.matches === (this.grid instanceof RowList)) return
    const panel = this.hasPanelTarget && !this.panelTarget.hidden ? await settleRow(this.panelFrameTarget) : null
    if (panel) return window.Turbo.visit(`/pages/${panel}`)
    this.start()
  }

  disconnect() {
    this.media.removeEventListener("change", this.switch)
    this.stop()
  }

  start() {
    this.stop()
    this.element.classList.toggle("grid--list", this.media.matches)
    this.media.matches ? this.startList() : this.startGrid()
  }

  // What was drawn goes, with its listeners: each starts from a fresh element.
  stop() {
    if (!this.grid) return
    this.grid.hideRow?.()
    this.grid.destroy()
    this.grid = null
    for (const target of [ this.viewportTarget, ...(this.hasListTarget ? [ this.listTarget ] : []) ]) {
      const fresh = target.cloneNode(false)
      ;[ "role", "aria-multiselectable", "aria-readonly", "aria-rowcount", "data-live" ].forEach(name => fresh.removeAttribute(name))
      target.replaceWith(fresh)
    }
    this.element.querySelector(".grid-empty")?.remove()
    this.toolbarTarget.replaceChildren()
    if (this.hasBulkTarget) { this.bulkTarget.replaceChildren(); this.bulkTarget.hidden = true }
    this.statusTarget.replaceChildren()
  }

  startList() {
    this.viewportTarget.hidden = this.viewportTarget.parentElement.hidden = true
    this.grid = new RowList(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue, editable: this.editableValue, memberId: this.memberValue,
      el: { toolbar: this.toolbarTarget, list: this.listTarget, count: this.countTarget, status: this.statusTarget }
    })
  }

  startGrid() {
    this.viewportTarget.hidden = this.viewportTarget.parentElement.hidden = false
    if (this.hasListTarget) this.listTarget.hidden = true
    const icons = Object.fromEntries(this.iconTargets.map(template => [ template.dataset.icon, template ]))
    this.grid = new Grid(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue,
      types: this.typesValue, editable: this.editableValue, memberId: this.memberValue, icons,
      el: {
        toolbar: this.toolbarTarget, bulk: this.hasBulkTarget ? this.bulkTarget : null, viewport: this.viewportTarget, count: this.countTarget, status: this.statusTarget,
        hint: this.hintTarget,
        // An embedded grid (M8) has no side panel; a row opens as its page.
        ...(this.hasPanelTarget && {
          panel: this.panelTarget, panelFrame: this.panelFrameTarget, panelLink: this.panelLinkTarget,
          panelTitle: this.panelTitleTarget, panelClose: this.panelCloseTarget,
          panelPrev: this.hasPanelPrevTarget ? this.panelPrevTarget : null,
          panelNext: this.hasPanelNextTarget ? this.panelNextTarget : null,
          panelPos: this.hasPanelPosTarget ? this.panelPosTarget : null
        })
      }
    })
  }

  addRow() {
    this.grid.addRow()
  }

  refresh() {
    this.grid.reload()
  }

  closeRow() {
    this.grid.closeRow?.()
  }

  previousRow() {
    this.grid.stepRow?.(-1)
  }

  nextRow() {
    this.grid.stepRow?.(1)
  }

  // Escape in the side panel closes it; J/K or Up/Down (when not typing in a
  // field) or Alt+Up/Down steps to the previous or next row in view order.
  panelKey(event) {
    if (event.defaultPrevented) return
    if (event.key === "Escape") return this.grid.closeRow?.()
    if (event.altKey && !event.ctrlKey && !event.metaKey && !event.shiftKey) {
      if (event.key === "ArrowUp") { event.preventDefault(); return this.grid.stepRow?.(-1) }
      if (event.key === "ArrowDown") { event.preventDefault(); return this.grid.stepRow?.(1) }
    }
    if (event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return
    if (event.target?.closest?.("input, textarea, select, [contenteditable='true'], lexxy-editor, trix-editor")) return
    const key = event.key.toLowerCase()
    if (key === "k" || event.key === "ArrowUp") { event.preventDefault(); this.grid.stepRow?.(-1) }
    else if (key === "j" || event.key === "ArrowDown") { event.preventDefault(); this.grid.stepRow?.(1) }
  }
}
