import { Controller } from "@hotwired/stimulus"
import { takeCarried } from "carry"

// A row's page form (M14). It takes back text carried from a side panel
// when the layout changed, and says so; and when the server refused values,
// it goes to the first field with a problem.
export default class extends Controller {
  static targets = [ "note" ]
  static values = { row: String }

  connect() {
    const carried = takeCarried(this.element, this.rowValue)
    if (carried) {
      this.noteTarget.hidden = false
      this.noteTarget.textContent = "Your changes from before are here and are not saved yet." +
        (carried.files ? " Files you chose there were not carried: choose them again." : "")
    }
    const problem = this.element.querySelector("[aria-invalid=true]")
    if (problem) {
      problem.scrollIntoView({ block: "center" })
      problem.focus({ preventScroll: true })
    }
  }
}
