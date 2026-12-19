import { Controller } from "@hotwired/stimulus"
import { Board } from "layouts/board"

// A board view (M7). The page gives it the view, the members a person
// field can name and whether this member may edit; the columns and cards
// it reads as JSON. The work is in app/javascript/layouts/board.js.
export default class extends Controller {
  static targets = [ "toolbar", "columns", "status", "panel", "panelFrame", "panelLink", "panelTitle", "panelClose", "panelPrev", "panelNext", "panelPos" ]
  static values = { table: Number, view: Object, members: Array, editable: Boolean, member: Number }

  connect() {
    this.layout = new Board(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue, editable: this.editableValue, memberId: this.memberValue,
      el: {
        toolbar: this.toolbarTarget, columns: this.columnsTarget, status: this.statusTarget, panel: this.panelTarget,
        panelFrame: this.panelFrameTarget, panelLink: this.panelLinkTarget, panelTitle: this.panelTitleTarget, panelClose: this.panelCloseTarget,
        panelPrev: this.hasPanelPrevTarget ? this.panelPrevTarget : null,
        panelNext: this.hasPanelNextTarget ? this.panelNextTarget : null,
        panelPos: this.hasPanelPosTarget ? this.panelPosTarget : null
      }
    })
  }

  disconnect() {
    this.layout?.destroy()
  }

  closeRow() {
    this.layout.closeRow()
  }

  previousRow() {
    this.layout.stepRow(-1)
  }

  nextRow() {
    this.layout.stepRow(1)
  }

  panelKey(event) {
    if (event.defaultPrevented) return
    if (event.key === "Escape") return this.layout.closeRow()
    if (event.altKey && !event.ctrlKey && !event.metaKey && !event.shiftKey) {
      if (event.key === "ArrowUp") { event.preventDefault(); return this.layout.stepRow(-1) }
      if (event.key === "ArrowDown") { event.preventDefault(); return this.layout.stepRow(1) }
    }
    if (event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return
    if (event.target?.closest?.("input, textarea, select, [contenteditable='true'], lexxy-editor, trix-editor")) return
    const key = event.key.toLowerCase()
    if (key === "k" || event.key === "ArrowUp") { event.preventDefault(); this.layout.stepRow(-1) }
    else if (key === "j" || event.key === "ArrowDown") { event.preventDefault(); this.layout.stepRow(1) }
  }
}
