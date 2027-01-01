import { Controller } from "@hotwired/stimulus"
import { Board } from "layouts/board"
import { panelKey, panelParts } from "grid/row_panel"

// A board view (M7). The page gives it the view, the members a person
// field can name and whether this member may edit; the columns and cards
// it reads as JSON. The work is in app/javascript/layouts/board.js.
export default class extends Controller {
  static targets = [ "toolbar", "columns", "status", "panel", "panelFrame", "panelLink", "panelTitle", "panelHold", "panelAnnounce", "panelClose", "panelPrev", "panelNext", "panelPos" ]
  static values = { table: Number, view: Object, members: Array, editable: Boolean, member: Number }

  connect() {
    this.layout = new Board(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue, editable: this.editableValue, memberId: this.memberValue,
      el: {
        toolbar: this.toolbarTarget, columns: this.columnsTarget, status: this.statusTarget, ...panelParts(this)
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
    panelKey(event, this.layout)
  }
}
