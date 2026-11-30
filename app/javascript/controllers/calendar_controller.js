import { Controller } from "@hotwired/stimulus"
import { Calendar } from "layouts/calendar"

// A calendar view (M7). The page gives it the view, the members a person
// field can name, whether this member may edit and the workspace's first
// day of the week; the rows in range it reads as JSON. The work is in
// app/javascript/layouts/calendar.js.
export default class extends Controller {
  static targets = [ "toolbar", "title", "previous", "next", "monthMode", "weekMode", "body", "undated", "status",
    "panel", "panelFrame", "panelLink", "panelTitle", "panelClose" ]
  static values = { table: Number, view: Object, members: Array, editable: Boolean, member: Number, weekStart: Number }

  connect() {
    this.layout = new Calendar(this.element, {
      tableId: this.tableValue, view: this.viewValue, members: this.membersValue, editable: this.editableValue,
      memberId: this.memberValue, weekStart: this.weekStartValue,
      el: {
        toolbar: this.toolbarTarget, title: this.titleTarget, previous: this.previousTarget, next: this.nextTarget,
        monthMode: this.monthModeTarget, weekMode: this.weekModeTarget, body: this.bodyTarget, undated: this.undatedTarget,
        status: this.statusTarget, panel: this.panelTarget, panelFrame: this.panelFrameTarget, panelLink: this.panelLinkTarget,
        panelTitle: this.panelTitleTarget, panelClose: this.panelCloseTarget
      }
    })
  }

  disconnect() {
    this.layout?.destroy()
  }

  previous() { this.layout.go(-1) }
  next() { this.layout.go(1) }
  today() { this.layout.goToday() }
  showMonth() { this.layout.setMode("month") }
  showWeek() { this.layout.setMode("week") }
  closeRow() { this.layout.closeRow() }

  panelKey(event) {
    if (event.key === "Escape" && !event.defaultPrevented) this.layout.closeRow()
  }
}
