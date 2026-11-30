import { Controller } from "@hotwired/stimulus"
import { Grid } from "grid/grid"

// The grid of a table's view. The page gives it the view, the
// members a person field can name, whether this member may edit, and the
// field types' names and icons; the fields and rows it reads as JSON. The work is in
// app/javascript/grid (Grid and the modules it mixes in).
export default class extends Controller {
  static targets = [ "toolbar", "viewport", "count", "status", "hint", "panel", "panelFrame", "panelLink", "panelTitle", "panelClose", "icon" ]
  static values = { table: Number, view: Object, members: Array, types: Object, editable: Boolean, member: Number }

  connect() {
    const icons = Object.fromEntries(this.iconTargets.map(template => [ template.dataset.icon, template ]))
    this.grid = new Grid(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue,
      types: this.typesValue, editable: this.editableValue, memberId: this.memberValue, icons,
      el: {
        toolbar: this.toolbarTarget, viewport: this.viewportTarget, count: this.countTarget, status: this.statusTarget,
        hint: this.hintTarget,
        // An embedded grid (M8) has no side panel; a row opens as its page.
        ...(this.hasPanelTarget && {
          panel: this.panelTarget, panelFrame: this.panelFrameTarget, panelLink: this.panelLinkTarget,
          panelTitle: this.panelTitleTarget, panelClose: this.panelCloseTarget
        })
      }
    })
  }

  disconnect() {
    this.grid?.destroy()
  }

  addRow() {
    this.grid.addRow()
  }

  refresh() {
    this.grid.reload()
  }

  closeRow() {
    this.grid.closeRow()
  }

  // Escape in the side panel closes it (unless something inside used the key).
  panelKey(event) {
    if (event.key === "Escape" && !event.defaultPrevented) this.grid.closeRow()
  }
}
